# Gate G3: the pool's models

Gate G3 (SMART-THREADS 4.4) stands before step 26, the worker pool. It
asks for the join-park round in the park model `probes/rt3/park.mlx`, a
model of a thief between its two compare-exchanges (the critic's H1 and
H3, "the least reviewed part of the plan"), and decisions 5.8 and 5.14.
This page is the preparation: what each model checks, its bound, its
result, the faults it catches, what the models found in the design, and
a brief for each decision. The gate is the owner's: nothing here passes
it, and the decisions stay open until the owner takes them.

What changed in the documents with it: RT 2.3 (the join rule's step 4
and the rules of the deques), RT 2.5 (a join's park counts as blocked,
which 3.6 #10 decided and RT had not taken), IF 8's call 90 (which waits
pass flag `idle`), step 26's text (it names the rules), RT 0.2's row of
the park model. Each is said where it is made below. Section 5 is the
independent check of this preparation: what it confirmed, what it
corrected, and what it added (two more rules, G3.6 and G3.7, with five
more fault variants and one more check in the models).

## 1. The models

| Model | Method | Bound | Result as written | Rules taken out, one at a time |
|---|---|---|---|---|
| `rt3/park.mlx` with its join round | host threads (main and 6 worker slots), a random delay between steps so that each window is open for microseconds; 30,000 rounds | the windows a random run hits; one queue for all deques; no step 3 (help) in the join | exits 13, three runs | 5 of the join round, each caught in every run; round 3's 6 as before (1.4) |
| `g3/joinword.mlx` | every interleaving (a depth-first search over the states, each state once) | 5 threads, two scenarios: 426 and 643 states | exits 13 | 6, each caught |
| `g3/steal.mlx` | every interleaving, as above | an owner over two scopes of two tasks, two thieves of two steals each: 1.8 million states; three steals each: 7.5 million; a deque of 1 then 2 entries | exits 13, both bounds | 9, each caught |

`probes/rt3/run.sh` and `probes/g3/run.sh` build every variant from the
model with `sed` (the variants' sources are kept beside the models, as
round 3 kept its own) and run it; `OUT=DIR` puts the programs and their
output elsewhere. Each run is bounded to 300 s; every program ran alone,
under `nice -n 15`, on the shared 4-processor build machine.

### 1.1 The join round in `rt3/park.mlx`

The park model of round 3 (RT 2.3, the park protocol: searchers, the
parked stack, the second look, a push's step b, retirement after 150 µs
parked) with a third kind of round, the join round, in two of every
five rounds (a full one and a quick one):

1. The main thread pushes TARGET (2) parents. A worker that takes a
   parent uses a child record again (its generation one more, state
   `queued`), pushes the child with the push protocol, gives a thief a
   moment, then follows the join rule: done? claim it (and run it here)?
   else park: counted as blocked with the blocker's test (H1), bit 31 set
   by a compare-exchange, `futex_wait` on the word with the value it
   set, the word read again after every return.
2. A child waits "in the kernel" for the gate (counted as blocked, with
   the blocker's test), counts its result, then ends: one exchange to
   done, and a wake when the exchange returned bit 31.
3. The main thread waits until every child is in its wait and every
   parent in its park (or claimed its child), then pushes one plain task.
   The gate opens only after that task ran: with both parents parked and
   both children blocked, someone must start a worker for it.

Right after it comes a quick join round: the gate open from the start, so
that children end while their parents are between the bit and the wait.
A finisher sometimes waits about a millisecond between its exchange and
its wake, so that its wake comes after its parent's join returned and the
next round used the record again; with `FINISH_XCHG` off it sometimes
waits between its load and its store. A joiner's wait has no deadline, so
a lost wake is a joiner asleep for ever, which the main thread's wait of
two seconds sees (exit 2). The bound of 6 slots is two more than the
round needs at once. An inline run at a spawn takes back the pusher's own
entry (2.3, step b), not the queue's top, which would be another thread's
task in a model with one queue for all deques.

New exits: 6 when a join returned while its child had not ended; 4 when
the main thread ran inline a task that waits for the gate, which the
main thread opens later (a task whose wait has the scope's body at its
other end; in the model it ends the run instead of hanging it). The
model's gate is a `kernel` wait, which E7018 does not refuse: a program
can write it (a pipe the body writes after its spawns), and it is the
case RT 2.5 states as not covered ("a `kernel` wait whose other end is
this program", LANG O4). With the design's push test it did not happen
in any run: only `no_push_test` exits 4.

Figures of the runs: 1.4.

The switches of the join round, each off in a variant:

| Switch | Off means | Exits |
|---|---|---|
| `JOIN_COUNTS` | a join's park is not counted (2.5 as round 3 wrote it) | 2, every run: the plain task stays queued, nobody started |
| `BIT_CAS` | bit 31 set by a store of the value read | 2, every run: a joiner asleep for ever |
| `FINISH_XCHG` | the finisher loads, then stores done | 2, every run: the same |
| `FINISH_WAKE` | the finisher never wakes | 2, every run: the same |
| `RECHECK` | a joiner whose wait returned takes its child for ended | 6, every run: a stale wake ended a join early |

What the bound does not cover: one queue stands for every deque and the
inbox, and "more is queued" is a global count, where the design has
per-worker deques and the WORK flag (RT 2.5); a join does not help
(step 3); a random run hits the windows it hits (the figures say how
often the rare ones were hit); the machine's memory order (x86) only.

### 1.2 `g3/joinword.mlx`: the join's word, every interleaving

The same rules as the join round, as steps of a state machine, with
every order of the steps taken. Two scenarios, each explored in full:

**A, the counts (H1).** J, a worker that runs a parent, joins child 1
(done? claim? else: counted as blocked, the blocker's test, bit 31 by a
compare-exchange, the wait), then parks as an idle worker (off the
active count, onto the parked stack, a second look for work). W, the
worker that took child 1: a kernel wait (blocked, with the blocker's
test) until the gate opens, its result, the exchange and the wake, then
it parks the same way. M, the main thread: pushes task X (step b: a
parked worker woken, else a start below the target, else inline when
nobody runs), waits until X ran, opens the gate. S, the worker that a
step b or a blocker's test woke or started. The pool: target 1 (two
processors), bound 3; J and W run, none is parked.

**B, the word and the record used again.** J joins child 1 as above,
then uses the record again for child 2 (generation one more, `queued`)
and joins that; W takes child 1 and ends it; W2 takes child 2 once it is
queued and ends it. So W's wake can come after J's first join returned,
while J is parked in its second.

Faults: STUCK (nothing can move and a thread has not ended: a lost wake,
or X queued with nobody while a worker could be had), EARLY (a join
returned while its child had not ended), TWICE (a child ran twice),
AFTER (a finisher read its record after its exchange, when the record
held the next child: rule FINISH_LAST, added by the check, section 5).
Exits 13 when every state passes, 2 at the first fault, with the
interleaving that leads to it (each line a thread and the number of the
step it is about to take; the numbers are in the source's comments).

Bound: the threads above, one record, two children, one task X; the push
reads no `searching` (the model has no searcher but the parking workers'
second look: the searchers are `rt3/park.mlx`'s); memory order
sequentially consistent (every step is one atomic action, which the
design's full barriers give, RT 2.3); `memory_wait` returns at once when
the word differs, else sleeps until a wake (no timeout; a timeout is a
stale wake, which B covers).

Figures, and the faults the variants find: 1.4.

### 1.3 `g3/steal.mlx`: a thief between its two compare-exchanges

Every interleaving of three threads:

- **The owner** (an outside thread with its slot, or a worker): scope 1
  spawns jobs 1 and 2 on records 0 and 1 and pushes them, pops once
  (its newest, claimed and run when the claim succeeds), joins 2 and 1
  (the join rule: a compare-exchange claims an unstarted job and runs
  it, else it waits for done), pops what is left of its deque (RT 2.3:
  before a slot is given back) and ends the scope. Scope 2 does the same
  with jobs 3 and 4 **on the same two records** (each one generation
  more), without the pop.
- **Two thieves**, two steals each: `top` read, `bottom` read, the
  buffer's pointer read, the entry read, a compare-exchange on `top`;
  then, in the window, a compare-exchange on the job's word from
  (generation, queued) to (generation, running), the run, done.
- **The deque** (Chase-Lev, RT 2.4): a buffer of one entry, which the
  second push grows into one of two; later indices wrap in it. An entry
  holds the job's record and the generation the record had at the push.

Checked after every step: POSITION (a steal took index t and came back
with an entry that is not the one at t, or with none: that one is lost
and the returned one seen twice), DOUBLE (a job's entry taken from the
deque twice, by a pop and a steal or by two steals; every job is pushed
once; added by the check, section 5: POSITION alone does not see a pop
and a steal take the same index), OTHER (a claim succeeded on a record that holds
another job than the entry's), TWICE (a job ran twice), SCOPE (a job ran
after its scope ended), DEADREAD (a thief read a scope that had ended),
FREED (a thief read a buffer a grow gave back), STUCK, LOST (at the end a
job never ran).

What the window can meet, and is in the model: the owner pops the last
entry against the thief (the race on `top`); the owner's join claims the
job and runs it; the scope ends and its records serve the next scope's
jobs; a grow replaces the buffer; an index wraps; the other thief takes
the next index; the deque is drained to empty.

Bound: one owner, two thieves, two scopes of two jobs, two records,
buffers of 1 and 2 entries (one grow), two steals a thief (three in the
wider run). Not in it: the owner's slot given back and taken by another
thread (its effect on the indices is the KEEP_INDEX switch), a second
grow, the free list's own compare-exchange (one writer, the owner, pops
it; RT 2.3), S4's half-deque steals and inboxes, remote groups; memory
order sequentially consistent. The deque's three orders (a push stores
the entry before `bottom`, a pop stores `bottom` before it loads `top`, a
steal loads `top` before `bottom`) are checked as orders: each has a
switch that takes its two accesses the other way round, which is what a
missing fence lets the machine do (section 5). The machines' own
reorderings beyond these are not modelled. (RT named only the push's
fence, in 2.4's table; the pop's and the steal's are now in RT 2.3.) A state is kept as a 64-bit fingerprint; two
states with the same fingerprint would hide the second one's subtree
(at 1.8 million states the chance of any such pair is about 10^-7).

### 1.4 The runs

All on the shared 4-processor build machine, one program at a time,
under `nice -n 15`, with `OUT` in a scratch directory.

**`rt3/run.sh`**: every variant three times, each bounded to 300 s (a
passing run takes some 20 to 30 s):

| Variant | Exits (three runs) | What it shows |
|---|---|---|
| `all_on` | 13, 13, 13 | the protocol with the join round |
| `no_rescan` | 13, 13, 13 | as in round 3: the task waits for the retire deadline, then the retiring worker's look finds it |
| `no_push_test` | 2, 4, 4 | round 3: "ends, tasks run inline". With the join round the main thread, finding no worker to start, runs a parent or a child itself, which waits for the gate the main thread opens later (exit 4: the body waits for itself, the case RT 2.5 states as not covered; a pool that starts no spare for a join round leaves the scope body to run what should have had a worker) |
| `no_retire_rescan` | 13, 13, 13 | as in round 3: more starts (22,014 against 16,116) |
| `no_inline` | 13, 13, 13 | with 6 slots a worker can always be started: nothing was run inline in any variant that passed |
| `round2_push` | 2, 2, 2 | as in round 3 |
| `no_second_look` | 2, 2, 2 | as in round 3 |
| `no_join_counts` | 2, 2, 2 | G3.1 |
| `no_bit_cas` | 2, 2, 2 | G3.2 |
| `no_finish_xchg` | 2, 2, 2 | G3.2 |
| `no_finish_wake` | 2, 2, 2 | G3.2 |
| `no_recheck` | 6, 6, 6 | G3.2 |

Figures of `all_on` (three runs): 82,200 to 82,800 wakes, 16,100 to
17,000 starts and as many retirements, 14 to 19 tasks found at the second
look, 6,400 to 6,500 by a retiring worker, none run inline; of 6,000 join
rounds 865 to 885 had both parents parked when the plain task was pushed
(the others had a parent that claimed its own child: no thief came within
its moment); 24,000 parents, of which 5,800 to 6,000 parked, 11,300 to
11,500 claimed their child and 6,600 to 6,700 found it done; 5,760 to
6,000 finisher wakes, of which 10 to 14 came after the record was used
again, and 1 to 4 park returns with the child not done (each followed by
a park again). So the rare window of G3.2 was hit about ten times a run,
and `no_recheck` failed on it every time.

(Round 3's figures in RT 0.2, 500 tasks found at the second look, are of
4 slots without the join round; with 6 slots most searchers find work
before they park.)

**`g3/run.sh`**: each model once (they are exhaustive), each variant
with one rule off:

| Model | Variant | Exits | States | Time |
|---|---|---|---|---|
| `joinword` | `all_on` | 13 | A: 426 (5 final), B: 643 (6 final); B saw 4 waits return with the child not done | 0.1 s |
| | `no_join_counts` | 2: STUCK in A | 201 | |
| | `no_bit_cas` | 2: STUCK in A | 288 | |
| | `no_finish_xchg` | 2: STUCK in A | 291 | |
| | `no_finish_wake` | 2: STUCK in A | 213 | |
| | `no_recheck` | 2: EARLY in B | A passes (422), B 370 | |
| | `no_finish_last` (section 5) | 2: AFTER in B | A passes (426), B 369 | |
| `steal` | `all_on` | 13 | 1,836,143 (7,885 final, longest interleaving 71 steps); 67,100 claims by thieves, 187,498 claims tried in the window after the job's scope ended or its record changed hands, all failing | 2.3 s |
| | `no_entry_gen` | 2: OTHER | 261,413 | |
| | `no_type_stable` | 2: OTHER | 261,413 | |
| | `no_keep_buffer` | 2: FREED | 713,494 | |
| | `no_keep_index` | 2: DOUBLE (POSITION, at 115,131 states, before the check added DOUBLE; the same interleaving, seen earlier) | 445 | |
| | `no_claim_first` | 2: DEADREAD | 2,188 | |
| | `no_take_claims` (section 5) | 2: TWICE | 26 | |
| | `no_push_order` (section 5) | 2: DOUBLE | 20,641 | |
| | `no_pop_order` (section 5) | 2: DOUBLE | 5,394 | |
| | `no_steal_order` (section 5) | 2: DOUBLE | 5,954 | |
| `steal_wide` (three steals a thief, a table of 2^25) | `all_on` | 13 | 7,529,533 (13,326 final, longest 75); 233,158 thief claims, 531,722 tried in the window | 9.9 s |

The chance that two of 7.5 million states share a 64-bit fingerprint
(and one subtree went unexplored) is about 1.5 x 10^-6.

The interleavings the variants print (in the `.txt` beside each program)
are the ones section 2 tells. Two of them in the model's own terms:

- `joinword`, `RECHECK` off, scenario B: J claims nothing (W took child
  1), parks with the bit; W ends child 1 (exchange, old value with the
  bit) but has not woken yet; J's wait returns at once (the word changed),
  its join returns, it uses the record for child 2; W2 claims child 2;
  J parks on it with the bit; **now W wakes**, for child 1: J's wait
  returns, J takes child 2 for ended while W2 still runs it.
- `steal`, `KEEP_INDEX` off: the owner drains scope 1's deque; thief 1
  reads `top` = 0 while the drain's pop is under way and `bottom` once
  it is done, and stops; the deque, empty, is set back to 0 at the
  scope's end; the thief reads the buffer and the entry at index 0 while
  scope 2 pushes job 3; scope 2 pushes jobs 3 and
  4, joins and drains them; the deque, empty, is set back to 0 again;
  thief 1's compare-exchange on `top` from 0 succeeds: it takes index 0
  of an empty deque, with an entry it read in between, and `top` is past
  `bottom`.

## 2. What the models found in the design

None of the models found a fault in the design as RT 2.3 and 2.5 now
read. They found five things the design needs and did not say (and the
check, section 5, two more: G3.6 and G3.7), each of
which an implementer can get wrong while following the text; each
variant that leaves one out fails. They are written into RT 2.3 and 2.5
and into step 26's text.

| # | What was not said | What goes wrong without it (the model's interleaving) | Written into |
|---|---|---|---|
| G3.1 | **A join's park counts as blocked.** 3.6 #10 decided it; RT 2.5 still said "a join's park ... do[es] not" count, and IF's call 90 called flag `idle` "a park" | J parks on child 1 (W claimed it) without counting; W blocks in its kernel wait; M pushes X: `active - blocked` is 1, the target: no start, and somebody "runs", so no inline run. X waits for W, W for the gate, the gate for X: STUCK (`joinword`, scenario A, `JOIN_COUNTS` off; `park.mlx`'s join round exits 2) | RT 2.5, RT 2.3 step 4, IF 8 call 90 |
| G3.2 | **The join's word: bit 31 by a compare-exchange, the word read again after every return of the wait, done stored by one exchange that returns the bit.** RT said only "park ... with bit 31 set so that the finisher wakes it" | a store of the bit puts `running` back over the finisher's `done` and nobody wakes (STUCK); a finisher's load and store lose a bit set in between (STUCK); a wake that came for the record's previous job ends the next job's join early (EARLY, scenario B: W's wake after J's first join returned and J parked in its second) | RT 2.3 step 4 |
| G3.3 | **A deque entry holds the record's index and its 32-bit generation**, and a taker compares against that. RT said a stale entry's claim fails "also when the record has been used again since (the generation)", not where the generation comes from | a thief takes job 1's entry and stops; the owner claims and runs job 1, ends scope 1, spawns job 3 on the same record; the thief takes the generation from the record and claims job 3 through job 1's entry (OTHER). Job 3 runs once, but on an entry that is not its own: its priority class, a group's affinity (S4) and the "why" of Observatory are another job's. With a short generation the same: a 16-bit one comes round after 65,536 uses of a record, some 6 ms, within one time slice | RT 2.3 (the join rule's step 2) |
| G3.4 | **A take is a claim first**: nothing of the record but its word is read before the claim. RT 2.6 says tasks not started "are dropped where they are taken" | a thief between its two compare-exchanges reads the job's scope (its cancel word, to drop it) after the owner joined the job and ended the scope: a read of a frame that is gone (DEADREAD) | RT 2.3 |
| G3.5 | **A deque's indices are never set back**: a slot's next owner, a worker's successor in the fixed table, continues `top` and `bottom` (64 bits). H3's fix puts the headers in a fixed table and says nothing of them | a thief reads `top` = 0 and stops; the deque is drained, set back to 0 at the scope's end, refilled and drained again; the thief's compare-exchange on `top` from 0 succeeds and takes an index whose entry is another (POSITION: one lost, one seen twice) | RT 2.3 |
| G3.6 (the check) | **The finisher's exchange is the last thing it does with the record** but the wake on its word's address: result, times, `worker`, `arenaBytes` stored before, a `large` context read and freed before. RT said the context block is "freed by whoever ran or dropped the job", not when | W ends child 1 by its exchange (bit 31 set) and stops; J's wait returns at once, its join returns, J uses the record for child 2, claims and runs it; W reads the record (to free `large`, or to store its times): it holds child 2 (AFTER, `joinword` scenario B, `FINISH_LAST` off). Freeing `large` then frees the next job's context | RT 2.3 step 4 |
| G3.7 (the check) | **Every take claims, and the deque keeps its three orders.** RT named Chase-Lev and a push's fence (2.4's table) and nothing of the pop's or the steal's; and the claim was said of "whoever pops it later", not of a pop that won its entry from the deque | without the claim the owner's drain pops job 1's entry after its join ran it: TWICE (`TAKE_CLAIMS` off). A pop that loads `top` before its store of `bottom` (x86 without the fence) takes the last entry while a thief that read the old `bottom` takes it too; a steal that loads `bottom` first, or a push that stores `bottom` first, the same: DOUBLE (`POP_ORDER`, `STEAL_ORDER`, `PUSH_ORDER` off). In the three order faults the claim still keeps every job to one run, but `top` passes `bottom`: later entries are not seen by thieves, a push takes the deque for full, and the deque is broken from then on | RT 2.3 |

And what the models confirm of the fixes already taken: **H3** (a record
stays a record of its class for the life of the process, its generation
never set back): with the chunk carved again and the generation starting
over, the thief's claim succeeds on job 3 through job 1's entry (OTHER,
`TYPE_STABLE` off; with the chunk given to a `Region` it would be a
write into its data, the critic's case). **A grown deque's old buffer is
kept** (H3's fix): given back at once, a thief that read the buffer's
pointer before the grow reads memory that is something else (FREED,
`KEEP_BUFFER` off). **H1** as G3.1.

Smaller, not changed in the documents:

- RT 2.3: "A thief or a joiner frees a record into its owner's free
  list." A record holds its job's result until the join reads it, so it
  is the joiner (the scope's thread, which spawned it: a `Handle` is
  `@local`) that frees it; a thief never does, or the join reads a
  record that serves another job. The free list then has one writer in
  S3. Whether a task can spawn into an enclosing scope it captured (a
  `*const Scope`) decides whether a record is ever freed by another
  thread than its spawner, possibly after that worker retired: IF does
  not say; if it can, the free goes to the pool's list of that class
  (H3), not to the retired worker's.
- The WORK flag (RT 2.5) replaces the park model's global count, as H1's
  fix says; neither model has the flag. A model of it is a small
  addition to `rt3/park.mlx` (a bit set by a push, cleared in step 1 of a
  park, set again by a second look that finds work) and is not done.
- Memory order: every model takes sequential consistency or x86's. The
  deque's three orders are checked as orders (section 5); the park
  protocol's full barriers (RT 2.3) are assumed; aarch64 is serial until
  L11 (decision 5.13).

## 3. The decisions

### 3.1 Decision 5.8: single-threaded speed against task bodies that allocate

What the models and the design say:

- **The pool's own records never touch the heap.** H3 and G3.3 to G3.5
  make job records type-stable, in the pool's chunks of their class for
  the life of the process, with generations that only count up, and the
  steal model shows why they must be: a record given back to a shared
  allocator is the critic's write into another object. So a spawn, a
  steal and a join take no heap lock under any option of 5.8: the
  decision is about task bodies' own allocations only.
- **Nebula's blur, the measure of step 26, will not show the lock.** Step
  24's loop is a `parallel_for` over 256 x 256 tiles, a body taking
  `scratch.local()`; Nebula's scratch pool takes blocks of 1 MiB and more
  (`projects/nebula/core/scratch.mlx`), which are the heap's large path:
  no lock since step 6, a kept mapping in a process with threads (RT
  3.5). A 4096 x 4096 layer is 256 tiles of milliseconds each, so a run
  takes the small path's lock some hundreds of times in all. Measured
  there, (a) and (c) come out the same, and "decide (c) in step 26" would
  be decided on no data.
- (c) costs a program without tasks nothing only if the regime gate is
  the compiler's (the whole-program fact "this program runs tasks",
  IF 9.9), not a load and a branch at run time.

**Recommendation: (a)**, as the plan has it, with one addition: step 26
measures a body that does allocate (`heap_shared_cache`'s shape: N tasks
that each allocate and free small blocks in their loop, with the plain
allocator and with `std.shared.heap`, at 1 and 4 workers), and (c) is
decided with that figure, and with 5.5 (a), which needs (c) only if the
owner wants hole (a) closed. Step 24 puts `scratch.local()` on the task's
arena or on `std.shared.heap`, so that Nebula does not depend on it.

### 3.2 Decision 5.14: the speedup step 26 must show

What bears on it:

- **The overhead the models count is small at the blur's grain.** A
  spawn is tens of ns, a steal two compare-exchanges, a park and a wake
  three kernel entries (RT 2.4); against 256 tiles of milliseconds, under
  a tenth of a per cent. The pool does not decide the number; the
  program and the machine do.
- **What the criterion times decides whether 3 x is reachable.** It
  times `nebula --script`, the whole program: start, the script's
  window frames drawn in memory, the new image, the dialog, the filter,
  any `shot` saved as PNG. Only the filter's loop runs in parallel.
  If the rest is a third of the serial time, 4 workers give at most
  1 / (1/3 + 2/3 / 4) = 2 x, whatever the pool does. Step 24's serial
  measurement does not exist yet, so the split is not known.
- **The machine.** "4 workers" on a 4-processor machine is 4 workers
  and the joining thread, which works too (the default target is 3,
  `allowed - 1`); and the build machine is shared by about fifteen jobs
  today, where the criterion asks for "nothing else running".
- The blur is a separable filter over u64 planes, partly bound by memory
  bandwidth, which does not grow with the workers; 3 x of the filter's
  own time is plausible on 4 processors and not certain.

**Recommendation: (b), with (a)'s numbers as the target**: the criterion
times the filter's loop (`filterBlocks`, with `MLX_TASKS=1`'s timestamps
or a clock read around it) at the default pool, against step 24's serial
time of the same loop: at least 3 x, and at most 5% slower with a pool of
one worker; the whole script's time is recorded beside it, not judged.
Step 24 records both the loop's time and the whole run's, so that the
owner sees the share before step 26. If the machine cannot be had alone,
the median of 9 runs is taken with the other jobs' load recorded beside
it. A miss holds the step until the owner decides, as the plan has it
(the check of section 5 struck "rather than holding the step", which
would have changed the criterion's consequence, not only its measure).

## 4. For the owner at this gate

- The three models run and pass as RT 2.3 and 2.5 now read; each rule
  they test, taken out, fails. G3.1 to G3.7 are written into RT (G3.6
  and G3.7 by the check, section 5); the owner sees whether they are
  wanted as written.
- 5.8: recommendation (a), and a measure of an allocating body in step
  26, since Nebula's blur will not show the lock.
- 5.14: recommendation (b): the filter's own time, 3 x and 5%; the whole
  run recorded beside it.
- Not modelled: the WORK flag, helping (step 3 of the join), S4's
  groups and half-deque steals, the machines' memory orders beyond the
  deque's three orders, a second grow, a slot taken by another thread.

## 5. The check of this preparation

An independent check read every model's scheduler and checks, ran every
model and variant again, read each variant's interleaving against the
reason given, tried to refute each finding from the documents' text, and
attacked the design from angles the preparation had left out.

**The method holds.** `joinword` and `steal` try every enabled thread in
every state; a state holds every byte that decides what a thread does
(the counters beside it are figures only); a fault is raised in the step
that makes it (EARLY at the join's return, TWICE and OTHER at the run,
POSITION and DOUBLE at the take, DEADREAD and FREED at the read), STUCK
and a job that never ran at the final states. Two simplifications were
checked for soundness: `joinword`'s compare-exchange and wait compare the
state and bit 31 without the generation (only J changes the generation,
and J is not in its wait then); `steal`'s spawn is one step (its fields
and its word together), which is sound because an entry carries the
generation: no entry with the new generation exists before the push, so
the order inside the spawn is the push's order, which `PUSH_ORDER` checks.

**What the check changed in the models.** `steal`'s POSITION was said to
cover "a steal or a pop" and covered steals only: a pop and a steal that
take the same index were not seen. DOUBLE (a job's entry taken twice)
now covers it, and an entry won with nothing written in it counts as
POSITION. New switches: `joinword` FINISH_LAST; `steal` TAKE_CLAIMS,
PUSH_ORDER, POP_ORDER, STEAL_ORDER. With every switch on the state
counts are unchanged (426 and 643; 1,836,143 and 7,529,533) and every
model exits 13; each new switch off fails (1.4). The thief's step names
in a trace are now right when STEAL_ORDER is off.

**The runs again**, on the same machine under a load of about 30, one at
a time under `nice -n 15`: `g3/run.sh` gave the exits of 1.4 for every
variant (states equal; `steal` 2.5 s, `steal_wide` 10.1 s). `rt3/run.sh`
gave, three runs each: `all_on`, `no_rescan`, `no_retire_rescan`,
`no_inline` 13; `round2_push`, `no_second_look`, `no_join_counts`,
`no_bit_cas`, `no_finish_xchg`, `no_finish_wake` 2; `no_recheck` 6;
`no_push_test` 4, 4, 4 (the preparation had 2, 4, 4: both are the
inline run of a waiting task, seen at different moments). `all_on`'s
join figures: 780 to 813 rounds with both parents parked, 5,050 to
5,290 parked joins, 5 to 9 finisher wakes after the record was used
again, 1 or 2 park returns with the child not done: fewer of the rare
windows than in the preparation's runs (10 to 14), and `no_recheck`
still failed on them every run. Each run took one to three minutes
under this load.

**Findings that stand, after the attempt to refute them.** G3.1 (RT 2.5
said, word for word, that "a join's park ... do[es] not" count, against
3.6 #10); G3.2 to G3.5 (each rule was absent from RT's text, and each
variant's interleaving fails for the reason given; the KEEP_INDEX one
was read step by step: the thief's stale `top` of 0 meets a deque set
back to 0). G3.3's harm is mild as the table says (the job still runs
once); it is a gap, not a fault. The arithmetic was checked: 65,536 uses
at about 100 ns a spawn and join is 6.5 ms; the fingerprint collision
chance is n^2 / 2^65, 9 x 10^-8 and 1.5 x 10^-6.

**Corrected in this page.** Section 1.3 cited "RT 2.4" for the pop's
and the steal's fences, which RT did not name (now G3.7, in RT 2.3).
Section 1.1 and 1.4 said that E7018 refuses the wait behind exit 4: the
model's gate is a `kernel` wait, which E7018 does not refuse; it is the
case RT 2.5 states as not covered. Section 3.2 struck "rather than
holding the step".

**Corrected in RT** (besides G3.6 and G3.7): step 4's count of a join's
park is std's before K4 and the kernel's with K4 (a park without `idle`
is counted by the kernel: std raising `blocked` too would count it
twice); the joiner parks again while the job "has not ended" (done,
failed or cancelled), not "is not done", and a wait can return
`interrupted`; the finisher is whoever ends the job, the dropper at a
cancel included; 2.5's `blocked` is "workers inside a `kernel` wait or
parked in a join"; 2.3's promise about queued work names the join's park.
SMART-THREADS step 26 names G3.6 and G3.7; 6.1's row says the models are
sequentially consistent.

**Cases the preparation left out, and what came of each** (M: now in a
model; T: the text corrected; R: reasoned, no change):

| # | Case | Result |
|---|---|---|
| 1 | the finisher reads or writes its record after its exchange (`large` freed, times stored) | M, T: G3.6 |
| 2 | a pop that won its entry runs the job without the claim | M, T: G3.7 (TWICE) |
| 3 | a pop loads `top` before its store of `bottom` (x86 without the fence) | M, T: G3.7 (DOUBLE) |
| 4 | a steal loads `bottom` before `top` | M, T: G3.7 (DOUBLE) |
| 5 | a push stores `bottom` before the entry | M, T: G3.7 (DOUBLE) |
| 6 | the job ends `failed` or `cancelled`: "parks again while it is not done" would park for ever | T |
| 7 | `memory_wait` returns `interrupted` (an event): the recheck covers it, the text now says so | T |
| 8 | with K4 the kernel counts a park that passes no `idle`; std raising `blocked` as well counts it twice | T |
| 9 | 2.5's definition of `blocked` still said kernel waits only | T |
| 10 | 2.3's promise about queued work left out the join's park | T |
| 11 | a task dropped at a cancel by its taker: the dropper ends the job and must exchange and wake like a finisher | T (with 6) |
| 12 | who frees a record: the joiner after it read the result; a range job's upper half is joined by the job that split it (2.7), so in S3 no thief frees one | R: 2.3's "a thief or a joiner frees" is wider than needed and harmless (the free list's tagged head allows several writers) |
| 13 | a stale wake for a record's previous job reaches the next job's joiner | M (B, RECHECK): already there |
| 14 | bit 31 left on the word when the record is spawned again | M (B): the spawn stores (generation + 1, queued) without it |
| 15 | a thief's claim on a record freed and not yet spawned again | M: the word is `free`, the claim fails |
| 16 | a chunk given back while a thief holds an entry it won but has not claimed (the deque is empty then) | M (TYPE_STABLE): safe only because of H3 |
| 17 | the join's park with H1 and helping: a joiner parks only when nothing is runnable, so WORK is clear and nobody is started; spares start only when help stopped at its limit with work queued | R: bounded by the pool's bound, a cost |
| 18 | a joiner that is not a worker (the main thread): not counted, it is no pool worker | R: as written |
| 19 | the wait with the value read: a finisher's exchange between the read and the wait makes the wait return at once | M: covered in A and B |
| 20 | an inline run on the main thread whose kernel wait has the scope's body at its other end | R, T: RT 2.5's stated gap; the G3 text's "E7018" corrected |
| 21 | a 16-bit generation in a pointer tag | R: G3.3's figure checked |
| 22 | a second thief arriving while the first is between its compare-exchanges, on a grown and wrapped buffer | M: in `steal` already |
| 23 | 5.8's premise that Nebula's scratch takes no heap lock: blocks of 1 MiB and more (`scratch.mlx` SMALLEST), the large path lockless (`general_purpose_allocator.mlx`, step 6, S1a) | R: confirmed |
| 24 | 5.14's bound: 1 / (1/3 + 2/3 / 4) = 2 | R: confirmed |

