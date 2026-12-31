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
more fault variants and one more check in the models). Section 6 is the
follow-up to what the check left open: the WORK flag, the join's help,
S4's groups and half thefts, a second grow, a slot handed to another
thread, and the states kept whole; three more models, two faults of the
design (G3.8, G3.9) and a hang that help adds (G3.10). Its own check
(6.5) found G3.9's fix incomplete (G3.13) and corrected the WORK model.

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
fence, in 2.4's table; the pop's and the steal's are now in RT 2.3.) A state was kept as a 64-bit fingerprint; two
states with the same fingerprint would hide the second one's subtree
(at 1.8 million states the chance of any such pair is about 10^-7).
Since section 6 the model keeps every state whole (48 bytes) and
compares them byte for byte: the counts are the same, so no collision
hid a state in these runs.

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
| `steal_wide` (three steals a thief; first a table of 2^25 fingerprints, since section 6 an index of 2^24 into 2^23 states kept whole) | `all_on` | 13 | 7,529,533 (13,326 final, longest 75); 233,158 thief claims, 531,722 tried in the window | 9.9 s |

The chance that two of 7.5 million states share a 64-bit fingerprint
(and one subtree went unexplored) was about 1.5 x 10^-6; kept whole
(section 6), the counts are the same, 1,836,143 and 7,529,533.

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
  fix says; neither model had the flag. Section 6: `g3/work.mlx` has it,
  every interleaving (`rt3/park.mlx` keeps its count).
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
- Not modelled here: the WORK flag, helping (step 3 of the join), S4's
  groups and half-deque steals, the machines' memory orders beyond the
  deque's three orders, a second grow, a slot taken by another thread.
  Section 6 models all but the memory orders; for the owner there:
  G3.8 and G3.9 (faults of S4's design, fixed in RT 2.5 with a rule
  each) and G3.10 (help hangs a task whose `kernel` wait has the joining
  frame at its other end: stated in RT, narrowing step 3 is a decision).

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


## 6. The follow-up: what the check left open

The check (section 5) left five things not modelled and one doubt about
the method. This section is their follow-up: three more models in
`probes/g3`, each explored in full like `joinword` and `steal` (a
depth-first search over the states, every order of the threads' steps
taken), and `steal.mlx` changed. Like the rest of this page it is
preparation: it passes no gate and takes no decision.

**The method.** Every model of this section keeps each state whole and
compares states byte for byte, so no collision can hide a state.
`steal.mlx` does too now (its 48 bytes a state in a store of 2^21, 2^23
for the wider run, about 100 and 400 MB): its counts are exactly those
of the fingerprints, 1,836,143 and 7,529,533, so the earlier runs lost
nothing to a collision. (`joinword.mlx` keeps its fingerprints: at 643
states the chance of a pair is about 10^-14.)

`probes/g3/run.sh` runs everything: with no argument every model of
`g3` and every variant, then `rt3/run.sh` (the park model, three runs a
variant, up to an hour on a loaded machine); `run.sh deque work help`
runs those alone.

### 6.1 The models

| Model | What it holds | Bound | As written | Rules out, one at a time |
|---|---|---|---|---|
| `g3/deque.mlx` | O1, an outside thread with slot 1: three jobs pushed (the buffer of 1 grows to 2, then to 4: **a second grow**), a pop, three joins, the drain, the scope's end, the slot given back. O2, **another thread that then takes the same slot** (a compare-exchange on its word) with the deque and the slabs: two jobs on records 0 and 1 again (one generation more; index 4 wraps in the buffer of 4), two joins, the drain, the end. Thief 1: two local steals. Thief 2: one **theft of half the deque** (n = (bottom - top + 1) / 2, at most 2), its entries then claimed and run in turn | 4 threads, 3 records, 5 jobs, buffers of 1, 2 and 4 | exits 13: 1,442,508 states | 6, each caught |
| `g3/work.mlx` | A: **the WORK flag**. A worker runs T0, which pushes X and Y onto its deque (each push: the entry, WORK set, step b), then waits in the kernel for a gate; P searches and parks (on the stack, off `active` and the searchers, WORK cleared, the second look, the wait, or the retire deadline); two spares; X waits for the gate, Y opens it. B: **S4's groups**: a worker of group 1 runs Z, which pushes Y into group 1's inbox and waits in the kernel for the gate Y opens; a worker of group 0 is parked and may retire; two spares; each group its own counts and WORK, one bound for both. C (the check, 6.5): as B, but the group-0 worker R runs a task U at first, then finds nothing, parks and may retire | A: target 2, bound 4, 4 worker slots; B and C: targets 1, bound 2. Deques and the inbox as atomic queues | exits 13: A 11,238 states, B 206, C 378 | A: 4, each caught; B: 1 (G3.9's fix), C: 1 (G3.13's), each caught |
| `g3/help.mlx` | A: **the join's step 3 against a steal and a scope's end**. J runs a parent: scope S spawns A and B, joins both, ends; scope S2 spawns D on A's record (one generation more), joins it. V runs another parent: C, joined. A thief with three takes (the oldest of J's deque, else V's; the take, then the claim). A join: done? claim? help (own deque, then the other's: take, claim, run, finish, back to the load)? park (bit 31 by compare-exchange, the wait, the word read again). B: **help and a `kernel` wait on the joiner**: J's parent spawns A and C, joins A, writes a pipe, joins C; C reads the pipe; a thief | 3 threads; help 1 deep (helped jobs do not join) | A exits 13 (63,799 states); B exits 2: STUCK (G3.10) | A: 2, each caught; step 3 out, A and B pass |

The switches, each off in a variant of `run.sh`:

| Model | Switch | Off means | Exits, states |
|---|---|---|---|
| `deque` | KEEP_BUFFER | a grow gives the buffer it replaced back at once | 2: FREED, 630,536 |
| | KEEP_ALL | the second grow gives the first buffer back, keeping only the one it replaced | 2: FREED, 939,074 |
| | KEEP_INDEX | the slot's next owner, the other thread, sets the header up anew (both indices 0) | 2: DOUBLE, 20,395 |
| | GIVE_LAST | O1 gives the slot back before its drain | 2: a third grow (bottom written by two threads), 81,885 |
| | HALF_SINGLE | a half theft takes its n entries by one compare-exchange of `top` from t to t + n | 2: DOUBLE, 238,692 |
| | HALF_CLAIMS | the entries a half theft took run without their claims | 2: TWICE, 1,706 |
| `work` | PUSH_SETS | a push does not set WORK | 2: HIDDEN in A, 6 (before 6.5: STUCK, 573) |
| | CLEAR_FIRST | a parking worker clears WORK after its second look found nothing (a step of its own), not before it | 2: HIDDEN in A, 25,770 (before: STUCK, 21,524) |
| | LOOK_SETS | a second look that finds a task does not set WORK again | 2: HIDDEN in A, 7,875 (before: STUCK, 6,294) |
| | BLOCKER_TEST | no blocker's test | 2: STUCK in A, 803 |
| | RETIRE_OTHER | the design as RT 2.5 first wrote it: a start that finds the bound used starts nothing | 2: STUCK in B (A passes), 6 |
| | PARK_TESTS (6.5) | G3.9's fix alone: a worker that parks at the bound does not read the other group's need | 2: STUCK in C (A and B pass), 11 |
| | `retire_tests` (6.5) | RETIRE_OTHER and PARK_TESTS off, RETIRE_TESTS on: a retirement redoes every group's test (the owner's other choice) | 13: A 6,454, B 69, C 94 |
| `help` | (none: as written) | | 2: STUCK in B (A passes, 63,799) |
| | SCENARIO_B | scenario A only | 13, 63,799 |
| | HELP | no step 3: a join whose job runs elsewhere parks | 13: A 25,568, B 625 |
| | HELP_CLAIMS | help runs what it took without the claim | 2: TWICE, 312 |
| | HELP_RECHECK | after a helped job the join returns | 2: EARLY, 629 |

Each run took under 4 s (`steal_wide`, kept whole, 29 s), one at a
time under `nice -n 15` on the shared machine. The figures of the
passing runs: `deque` 86 second grows while thief 1 held the first
buffer's pointer, 20,124 half thefts that took two entries, 16,012
pushes into a slot an earlier index used; `work` A: 17 blockers' tests
read WORK clear while a task was queued (each time the parker that had
cleared it was still to make its second look, which found the task:
since 6.5 the model checks this at every test, fault HIDDEN), 36
tests woke or started a worker with nothing queued (a stale WORK: a
spare that finds nothing, the cost the design accepts), 260 tests read
WORK set with enough running and did nothing; `work` C: 3 parked
workers of group 0 told to retire, 2 parking workers that handed their
place to group 1; `help` A: 1,727
jobs run by help, 1,303 of them of another scope than the joined job's,
17 wakes for a record's earlier job that reached a joiner and were read
again.

### 6.2 What the models found in the design

| # | What | The interleaving (the model's) | Written into |
|---|---|---|---|
| G3.8 | **A theft of half the deque by one compare-exchange breaks Chase-Lev** (a fault of the design: RT 2.5 said "remote ones half the deque" on a Chase-Lev deque, and that is how half is taken in one step). The owner's pop takes every index above `top` without a compare-exchange (only the last entry is contended), so a thief that read `top` = t and `bottom` = b and then moves `top` to t + n claims indices the owner popped meanwhile | O1 pushes jobs 1, 2, 3 (indices 0 to 2); thief 2 reads `top` 0 and `bottom` 3: half is 2, indices 0 and 1. O1 pops index 2 (job 3) and runs it, joins jobs 2 and 1 (claims and runs each), drains: pops index 1 (job 2's entry, no compare-exchange since 0 < 1), starts its pop of index 0. Thief 2 reads the buffer and entries 0 and 1, compare-exchanges `top` from 0 to 2: nobody changed `top`, it succeeds, and job 2's entry is taken twice (DOUBLE); O1's pop of index 0 would then lose `top` and put `bottom` back to 1, below `top`: the deque broken from then on (the model stops at the first fault). The claims keep each job to one run | RT 2.5: a theft of half is that many steals, each `top` by one; the entries go to the thief's deque as they are and are claimed when taken (HALF_CLAIMS); SMART-THREADS step 32 |
| G3.9 | **Groups under one bound hang** (a fault of the design: RT 2.5 gives each group the park protocol "with counts of its own" and the pool one bound). A group's push and its blocker's test can only wake its own parked workers or start one; another group's parked workers hold the bound, and their retirement makes no test again | W (group 1) runs Z; Z pushes Y into group 1's inbox: no group-1 searcher, none parked, `active - blocked` = 1, the target: no start, and W runs, so no inline run. Z waits in the kernel for Y's gate: `blocked` raised, the test: WORK set, 0 < 1, but the bound of 2 is held by W and P1, parked in group 0: nothing. P1 retires at its deadline; nobody tests again: Y stays in the inbox, Z waits for ever (STUCK, 6 states). Not RT 2.5's stated gap (a pool whose workers all wait in the kernel): here one is idle | RT 2.5: a start that finds the bound (or the grant) used retires a parked worker of another group first (pops it, counts it out, wakes it to end), then starts its own (RETIRE_OTHER; B then passes, 206 states). Not enough alone: G3.13. A retirement that tests every group again would also end it, a retire deadline (1 s) later: the owner's choice. SMART-THREADS step 32 |
| G3.10 | **Help can run a task above the frame its `kernel` wait waits for.** Step 3 runs any task it can take on the joiner's stack; the joining frame goes on only after it. Not a fault of the rules (each is needed, scenario A), but a hang the design did not state: RT 2.5 stated the inline run at a spawn and the pool at its bound | J's parent spawns A and C onto J's deque and joins A; T takes A (the oldest) and claims it; J's claim fails; help pops C from J's own deque and claims it; T runs A, ends it (no bit 31: nobody to wake). C would read the pipe that the parent writes after its join of A: J cannot go on, T finds nothing: STUCK. Without step 3 the program ends in every order (625 states): J parks, T ends A and wakes J, the parent writes, then J claims C or T, which took C, reads the pipe | RT 2.3 step 3 and 2.5's "not covered": stated, as LANG O4's "`kernel` wait whose other end is this program". Narrowing step 3 is the owner's decision (6.4); SMART-THREADS step 26 |
| G3.11 | **Every buffer a grow replaced is kept**, not only the last, until the pool has no thread. H3's fix said so; RT 2.3 had not taken it (it named only the indices and the fixed table) | thief 1 reads `top`, `bottom` and the pointer of the buffer of 1; O1's second and third push grow it to 2, then to 4, and the second grow gives the first buffer back (KEEP_ALL off); the scopes run on; thief 1 reads its entry from the buffer given back (FREED) | RT 2.3 (rules KEEP_BUFFER, KEEP_ALL); SMART-THREADS step 26 |
| G3.13 (the check, 6.5) | **G3.9's fix alone hangs when the other group's worker is running at the blocker's test.** A start can only retire a worker that is parked then; one that parks later makes no test | W (group 1) runs Z: Z pushes Y into group 1's inbox (no searcher, nobody parked, `active - blocked` 1: nothing), raises `blocked`, tests: WORK set, too few, the bound of 2 used, group 0's stack empty (R runs U): nothing. R ends U, finds nothing in group 0, parks, makes its second look (group 0 only), retires at its deadline: nobody tests again, Y stays queued, Z waits for ever (STUCK, 11 states) | RT 2.5: a worker that parks at the bound, after its second look, reads the other groups' WORK and counts and, for a group with WORK set, too few running and nobody parked, takes itself off its stack, is counted out and starts that group's worker (PARK_TESTS; with RETIRE_OTHER, B and C pass). The owner's other choice (a retirement that tests every group) ends B and C alone; SMART-THREADS step 32 |
| G3.12 | **An outside slot is given back after its owner's last pop.** RT 2.3 said the owner "pops what is left of its deque first", for the chunks' sake; the deque needs it as an order: the store that frees the slot after the drain, nothing of the deque touched after it | O1 gives the slot back, then drains; O2 takes the slot and pushes job 4 at index 1 while O1's drain, which still sees `bottom` above `top`, pops index 1: O1 takes job 4's entry and runs another thread's job, and O2's next push reads `top` and `bottom` in the middle of O1's pop (`bottom` below `top`) and takes the deque for full: a third grow the model has no buffer for (the indices are broken) | RT 2.3 (GIVE_LAST; KEEP_INDEX with the slot taken by another thread: DOUBLE as in `steal`); SMART-THREADS step 26 |

What the models confirm as RT now reads: **WORK** (RT 2.5): the push
sets it, a parking worker clears it in step 1 before its second look,
a look that finds a task sets it again, the blocker's test reads it; with
the four rules it never hides a task, and each one taken out hangs. For
CLEAR_FIRST the interleaving: P's second look finds nothing; T0 pushes X
(WORK set, no searcher: P, still on the stack, is popped and woken) and
Y (P counts as searching now: nothing); P clears WORK; P takes X, the
last searcher with Y queued: step b finds no one parked and `active -
blocked` at the target; A blocks: its test reads WORK clear; P runs X,
which blocks: WORK clear again. Y is queued with every worker blocked on
its gate. **Help** (RT 2.3 step 3) against steals, a record used again
and the scopes' ends, with two parents that help each other: help claims
what it takes (else J helps itself to C's entry, which V's join had
claimed and run: TWICE) and reads its job's word again after each helped
job (else J's join of D returns while D runs on the thief: EARLY). **A
slot handed to another thread** behaves as the same thread going on,
given G3.12 and KEEP_INDEX: nothing of the owner's identity is in the
deque, the slabs' free list has one writer at a time, and the records
stay type-stable (H3).

### 6.3 What each model does not cover

- `deque`: one local and one remote thief; a half theft of at most two
  entries, run by the thief in turn: not pushed into a deque that others
  steal from (their entries are as any deque's: index and generation,
  claimed when taken); no third grow; two owners of one scope each; the
  free list's own operations (one writer at a time, RT 2.3); the inbox
  (RT does not say its structure: a queue of entries that claims like a
  deque is covered by these rules only if it is one; any other needs a
  model of its own).
- `work`: three scenarios of one blocker each (two groups at most, one
  bound of 2 in B and C); a worker told to retire is counted out at
  once, its thread's end is not modelled (for that moment the pool has
  one thread above its bound, which a kernel bound or a grant can refuse
  the start: RT 2.5 says so and leaves it open); a group's task waits
  while other groups' workers stay busy (they never take its inbox), so
  under steady load in another group it waits until one of them parks:
  stated in RT 2.5, not a hang the model can show;
  the deque and the inbox as atomic queues (their races are
  `steal`'s and `deque`'s); the last searcher's "more is queued" by a
  look, as RT 2.3 says (the critic's H1 fix proposed "WORK is set", which
  RT did not take; it would start more spares, not fewer); no inline run
  is reachable in the scenarios; no K4 (the kernel's count and the spare
  parked ahead: with groups, RT does not say whether the spare word is
  the pool's or a group's); two groups; no interactive headroom or
  pinned workers (at most 8 at once: a ninth affinity's tasks wait like
  G3.9's, and RT says nothing of it).
- `help`: help one level deep (helped jobs do not join); the limits of
  32 levels and a quarter of the stack are not modelled (they only
  choose between help and park); no counts (`joinword` and `work` have
  them); one thief. Scenario B holds for a thread that is not a worker
  too (it helps from its own outside deque, where C is).
- All: memory sequentially consistent, as sections 1 and 5 say.

### 6.4 For the owner

- G3.8 and G3.9 are faults of S4's design (step 32), not of S3: each
  model fails as RT 2.5 wrote it and passes with the rules now in RT
  2.5. For G3.9 the owner chooses between the rules written (a start
  retires another group's parked worker at once, and a parking worker
  at the bound hands its place to a group in need: G3.13 showed the
  first alone hangs) and a retirement that tests every group again (a
  second's delay; it alone passes B and C).
- G3.10 is a hang that the join's step 3 adds to LANG O4's open case;
  RT now states it. The choice: (a) keep step 3 as it is, stated (the
  plan as it stands); (b) help only within the awaited job's own subtree
  (for example from the deque of the worker that runs it, entries pushed
  since it started; not modelled, and a helper that claims after that
  worker ended the job and pushed other work needs a rule of its own;
  it removes this hang, since a task of A's own subtree ends before A
  does, so one that waits for code after `join(A)` hangs the program in
  every order, help or not: the check, 6.5);
  (c) no help: the joiner parks, counted as blocked (H1), and a spare
  runs the work (`help_no_help` passes A and B; it costs threads up to
  the bound and a park and a wake a join).
- G3.11 and G3.12 are rules H3's fix and RT's text implied and RT 2.3
  now states; each taken out fails.
- Nothing here passes gate G3.

### 6.5 The check of the follow-up

An independent check of sections 6.1 to 6.4: each model's scheduler and
checks read against RT's text, every model and variant of `g3` built and
run again (`run.sh joinword steal deque work help`: every figure of
sections 1.4 and 6.1 came back the same, `work`'s as corrected below;
`rt3/run.sh all_on`, three runs, each exits 13: its model did not
change, so its variants were not run again), and the cases the follow-up's scenarios could not
reach looked for.

**What stands.** `deque.mlx`: every thread's step is enabled whenever
RT lets it run (an owner always, a thief while it has attempts, O2 once
the slot's word is free); the grow, the pop's last-entry
compare-exchange and a thief's compare-exchange are single steps, which
is exact here since only the owner writes entries and the copy comes
before the pointer's store; the BROKEN check runs after every step,
FREED at every read, TWICE, SCOPE and OTHER at every run; each of the
six variants fails for the reason the table gives (the interleavings
read: KEEP_INDEX's DOUBLE is `top` reset to 0 and climbing back to the
value a stale thief holds; GIVE_LAST's O1 pops and runs O2's job 4
before the third grow). G3.8, G3.11 and G3.12 stand. `help.mlx`: the
take and the claim are separate steps for the thief and for help, a
failed help claim goes back to the load, the park is joinword's; the
three variants fail as stated, and scenario B's STUCK is J holding C
(claimed, waiting for the pipe) above the frame that writes it. G3.10
stands. `steal.mlx` keeps its states whole: read, and its counts were
the fingerprints'.

**What was wrong, and is corrected.** In `work.mlx`:
- The blocker's test woke a parked worker whenever WORK was set; RT 2.5
  makes "too few running" the condition for the wake as for the start.
  The model is now RT's (a test with WORK set and enough running does
  nothing: 260 such tests in A).
- `queued()` counted A's deque for group 1, so a group-1 test or look
  could see a group-0 task (harmless in B, which has none, but wrong in
  a variant that tests every group: it reported a false fault).
- RT's claim that a clear WORK hides a task only while the worker that
  cleared it has its second look to come was a sentence, not a check.
  Every blocker's test now checks it (fault HIDDEN). PUSH_SETS,
  CLEAR_FIRST and LOOK_SETS off now fail with HIDDEN, at the test that
  reads the hidden task, before their hang (the table in 6.1).

**What the check added.** Scenario C and G3.13 (6.2): G3.9's fix as
written hangs when the other group's worker is still running at the
blocker's test, the more common case (a group's idle workers park one
by one, each after its last task). Rule PARK_TESTS, now in RT 2.5,
closes it with the parked stack and the pool word as a pair like the
push's and the park's: the blocker raises `blocked`, then reads the
stacks; the parker pushes itself, then reads the counts; one sees the
other. Variant `retire_tests` runs the owner's other choice alone (a
retirement that redoes every group's test): B and C pass with it, a
retire deadline later. RT 2.5 now also says that a worker told to
retire is counted out before its thread ends (one thread above the
bound for a moment, which a kernel bound or a grant can refuse; what
the start does then is open), and that a group's task waits while other
groups' workers are busy until one of them parks. For G3.10 (b), the
argument that subtree help removes the hang (6.4).

**What was not refuted, and not proven either.** G3.8's fix (single
steals) is one of two known ways; the other, an owner's pop that
compare-exchanges `top` whenever fewer than the largest half lie between
`top` and `bottom`, keeps a batched theft and costs the owner a locked
instruction near the end of its deque; not modelled, and not needed
unless the owner wants batched thefts. The models stay sequentially
consistent (section 5).

Nothing in this section passes gate G3.

## 7. Where the code holds the rules

The pool as built (step 26, `std/src/task/`), read against every rule
here, and each rule taken out of the code, one at a time, to see which
test fails. "The model alone": no test can tell, for the reason given.
What the tests are: 955 to 959 as step 26 lists them; 960 (signals,
forks, a late alert), 961 (straits: a thief stopped between its two
compare-exchanges by `raw.holdThieves`, entries left behind, joins deep
in the stack, starts and records refused), 962 (a storm of all of it on
more workers than processors, a program that ends in the middle), 963
(the deque alone, four thieves).

| Rule | Where | Without it |
|---|---|---|
| G3.1, H1 | `pool.mlx` `parkOn` calls `beginBlock`, which raises `blocked` and brings a worker when WORK is set and too few run | not counted: 957 (`joins`), 961; counted, nobody brought: 957, 961 (`aroundPark`) |
| G3.2 | `parkOn`: the bit by a compare-exchange from the value read, the word read again after every return; `finish`: one exchange that returns the bit | 957 (`endsMeetParks`) hangs in most runs, 956 at times |
| G3.3 | `job.mlx` `entryOf`, `claim`; the generation one more in `release`, never 0 | 961 (`stoppedThief`) |
| G3.4 | every taker (`work`, `help`, `offer`, `finishJob` in `pool.mlx`) claims before it reads; `trim` reads the word alone (`jobs.waits`) | with G3.7's |
| G3.5 | `deque.mlx` has no store that sets an index back, but `forget`, in a forked child with one thread; the table of deques (`pool.mlx` `owners`) is static | 957 |
| G3.6 | `pool.mlx` `finish` is the last statement of `execute`, `executeForeign` and `finishJob`'s way through them; `outcome` and `discard` come before it. A large context goes back with the record, by the joiner (`job.mlx` `release`) | the outcome after it: 956, 962; the drop after it: 956 (`dropsFirst`); a note on the record after it (`arenaBytes`): the model alone, nobody reads it but a report |
| G3.7 | the claims as G3.4; `deque.mlx` `push`, `pop`, `steal` in the three orders | no claim at a worker's pop: 961 (`entriesLeft`); none in a help: 956, 958, 962; a push, a pop or a steal out of order, the last pop without its exchange: 963 |
| G3.8, G3.9, G3.13 | not built: thefts take one entry, there are no groups (step 32) | |
| G3.10 | not covered, as 6.4 states: `help` runs whatever its deque or a theft gives | |
| G3.11 | `deque.mlx` `grow` puts the old buffer on `kept`; `dropKept` runs under the parked stack's word, when no worker's thread is left (`pool.mlx` `atWorkersEnd`) | the model alone: the thief's window is two instructions |
| G3.12 | `pool.mlx` `giveSlotBack` drains, forgets the owner, then clears the slot's bit. The drain itself is for the deque's room: an entry left there fails its claim | 957 |
| H2 | `std/src/thread.mlx` `joinWithin` marks the pair kept after the exit word is 0; `takePair` takes one that is kept or detached with the exit word 0 | std.thread's tests |
| H3 | `job.mlx` `addChunk`: a chunk's class is its address's low bits, for good, and nothing unmaps one | the model alone (nothing to take out) |
| H4 | `waits.mlx` `kernel` and `underScope` link the thread in (`tree.mlx` `enterWait`), then read the cancel word; `cancel` marks, then `endWaits` | the second read left out: 956; the waits not ended: 956, 962 |
| The push and the park (2.3, step b) | `offer`: entry, `bottom` with a full barrier, WORK, `searching`; `rest`: off `active`, WORK cleared, off `searching`, every deque again | no second look, or before the count goes down; WORK set after the look for a searcher (one run in ten); a set WORK relied on: 957, 961 |
| The last searcher that takes a job brings another while more is queued | `work`, after its claim | 957, 961 |

On x86-64 each pair of "store mine, then load yours" has its locked
instruction (read in the machine code of test 957, `-O2`): `push` and
`pop` store `bottom` with `xchg`, WORK, the counts and `searching`
change with `lock` instructions, `parkOn` sets its bit with `lock
cmpxchg`, `finish` is an `xchg`. The loads of `steal` need none there.
aarch64 is serial until L11 and was not read.
