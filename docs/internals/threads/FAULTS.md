# Page faults without the kernel's one lock

A design, with its measurements and its models, and from section 10 on
what was built from it and what that measured (steps F0 to F3; F5 is
not built). It answers the second of the two weak places found on
2026-12-30 (SMART-THREADS.md, "Phase C on brixOS": "faults do not grow"):
a page fault is still made under the kernel's one lock (G, `smp.mlx`), so
four threads that touch new pages manage fewer pages a second than one.
The first weak place (one pair of threads on one word) is not this
document's.

What is wanted: (a) a program's fault on its own anonymous memory that is
not there yet is made without G, in one process with several threads and
in several processes at once; (b) the same for copy-on-write breaks and
for pages of files that are in memory already, where that comes out
simply and rightly; (c) frames are taken and given back without G, and a
page is cleared under no lock. Everything rare goes the old way, with G,
as `words.mlx`'s `Way.OLD` does.

The aim, in the bench of 2026-12-30 (`touch`: threads that map 32 MiB
each, write every page once and unmap): four threads at least 2.5 times
the pages a second of one, the same for four processes, one thread not
more than 3 percent slower than now, and a fault with one processor not
above 9,170 instructions.

Where this text says "measured", section 1 says how. Where sections 1
to 9 say "expected", nothing was built when they were written and
nothing proved it; section 10 says what the built kernel did. The aim
above was not reached in full: one thread is faster and a fault with
one processor is 3,503 instructions, four threads make more pages a
second than one, but 1.35 to 2 times and not 2.5.

The design was read once more against the code, to break it, on
2026-12-30. Section 9, "What the attack found", says what that changed
here and why; sections 2 to 8 are the design as corrected.

## 1. Where a fault's time goes today

Measured on 2026-12-30 with the trunk's kernel (8684a62d7) and copies of
it that read the time-stamp counter at eleven places of a fault and print
the sums when `system_info` is asked (thrown away; the probes cost about
fifteen instructions each where they stand). Two clocks:

- **Instructions**: `tools/check_brix_passes.sh --runs 1`, whose QEMU
  runs single-threaded under `-icount shift=0`, so the counter counts the
  guest's instructions; its workload (every coreutils program, the native
  calls' tests, two computations) at one processor, phase 0. The same run
  every time, whatever the host does.
- **QEMU's time**: the bench (`bench.py`, four processors on four of the
  host's, MTTCG), the host's counter at 2.1 GHz. The host was shared with
  other work (load 1 to 2.5, at times 10: those runs are not used).

### 1.1 Instructions

A fault of the workload, from user mode, 15,438 of them between two
readings (the probes' kernel; the check says 9,579 for it, the trunk has
9,170):

| part | instructions |
|---|---|
| the entry up to G taken | 476 |
| up to the fault's handling | 103 |
| the handling (`Process.fault`) | 8,606 |
| the way out up to the unlock | 522 |
| the unlock | 168 |

By kind: 2,252 of them (15 %) are first touches of anonymous memory and
take 39,837 instructions each in `Process.fault`; the other 13,186 (a
page of a packed file, a copy-on-write break, a page another thread made
meanwhile) take 3,272 each. So the first touches are two thirds of all
the instructions faults cost.

A first touch's 39,837 instructions are: 193 to find what holds the
address, 6,947 for the faulting page, 32,697 for the pages after it (up
to `FAULT_AROUND`, 16, in all). A page made in a fault, over all 21,867
of them: 4,423 to take a frame and clear it, 719 to map it (its tables'
clearing included); by that a first touch makes seven or eight pages.
**Of the 4,423, 4,201 are the clearing**: `Bytes.fill` copies a page of
zeros with `rep movsb`, and under `-icount` that is one instruction a
byte. So about four fifths of a first touch's instructions clear its
pages, more with its tables.

That is QEMU's way of counting, and of running: a real processor moves
4 KiB in one fast string operation. But it is what the bound of 9,170 is
made of. With the clearing as `rep stosq` (512 steps a page; one line of
`bytes.mlx`, tried and thrown away) the same check says, one run each:

| | trunk | `rep stosq` |
|---|---|---|
| a fault, one processor | 9,170 | 4,283 |
| a fault, four processors | 10,326 | 5,412 |
| a call, one processor | 3,850 | 3,786 |

### 1.2 QEMU's time

`touch` with one thread, the trunk with probes (85,700 and 86,600 pages a
second; 89,300 without them): 5,460 faults a second of 16 pages each. A
fault, in the host's cycles:

| part | trunk | with `rep stosq` |
|---|---|---|
| the entry up to G taken | 2,600 to 7,000 | 1,860 |
| up to the handling | 510 | 500 |
| the handling | 339,600 | 84,100 |
| of it: finding what holds the address | 1,000 | 850 |
| of it: clearing, 16 pages | 302,600 | 45,700 |
| of it: taking 16 frames off the list | 17,200 | 20,800 |
| of it: mapping 16 pages | 11,200 | 9,700 |
| the way out up to the unlock | 11,400 | 8,000 |
| the unlock | 920 | 650 |
| all of it, with G held | 359,000 | 95,200 |

One `memory_unmap` of the 32 MiB holds G for 5.7 to 6.1 million cycles
(13 a second on the trunk, 36 with `rep stosq`).

So with one thread the kernel holds G for 93 % of the second on the
trunk, and for 79 % (and the unmaps for 10 % more) with `rep stosq`. That
is why four threads are no faster than one: with four, each fault waits
496,000 cycles for G (measured, `rep stosq`). And 89 % of a fault's time
under QEMU is the clearing byte by byte.

The bench without probes, medians of three runs taken in turns (six
figures for `touch`), pages a second:

| | trunk | `rep stosq` |
|---|---|---|
| `touch`, 1 thread | 89,300 | 298,900 |
| `touch`, 4 threads | 74,800 | 245,300 |
| map, touch 64 pages, unmap; 1 thread | 84,700 | 251,500 |
| the same, 4 threads | 60,600 | 173,900 |

### 1.3 What follows

1. **The clearing is the cost under QEMU and under `-icount`, and it is
   QEMU's own.** `rep stosq` makes one thread 3.3 times as fast in the
   bench and halves the fault's instructions; on a real processor a page
   is cleared in a tenth of a microsecond either way, and which of the
   two forms is faster there is not known (the owner's EPYC may prefer
   words: before Zen 3 the byte form is not the fast one). It is step F0,
   alone, and its gain is to be called QEMU's.
2. **Nothing but leaving G makes four threads faster than one.** After F0
   four threads are still at 0.82 of one.
3. **The clearing has to be outside G and outside whatever a change of
   the space waits for**: it is half of what is left.
4. **Taking a frame costs as much as mapping it** (1,300 cycles each under
   QEMU): the free list is threaded through the frames, so a frame is
   read to take it and written to give it back. A list that does not
   touch the frames it holds is worth its own step (4.5).
5. **The way out** (8,000 cycles, 522 instructions: the passes over the
   threads that end every entry with G) goes with G.
6. What stays under G in the bench is `memory_map` and `memory_unmap`: a
   tenth of one thread's second after F0, which bounds four threads at
   about three times one (expected, by that share alone).

## 2. Which faults leave the lock

A fault is made without G when all of this holds, and goes the old way
otherwise, before it has changed anything:

- it comes from user mode, at an address of the program's half, and its
  thread was told nothing (`Thread.notice` is 0);
- the process has no change of its space that waits (`changeCount` is 0);
- the page's entry is empty, and what holds the address is the break, the
  stack or an anonymous region: a first touch, read or write; or the
  entry is there and allows the access (another thread made the page
  between the fault and now): nothing to do;
- the space is not claimed (4.1), and the processor has a cleared frame
  for the page and for each table it might need.

The old way, with G, as today: an address nothing holds, a write where
writing is not allowed (the program's mistake: its report and its event
are made where they are made now, 4.7); a page of a memory object, of a
packed file, of a file; a held entry; a process with a change that waits;
memory that is nearly out; and, until step F5, every copy-on-write break.

## 3. Three shapes, and the one chosen

What has to be guarded is the same in each: while a fault reads what
holds an address and writes an entry, `memory_map`, `memory_unmap`, a
protect, a branch, `process_replace`, the end of the process or a remap
must not change the regions or the entries under it.

**A lock for each space** (a small lock, `spin.mlx`'s, taken by a fault
and by every change). Right by construction, and the fault's writes can
stay plain stores. Against it: every fault of a process writes the one
word, so its threads pass a cache line around twice a fault and wait for
each other; a change that holds it long (a branch walks the whole space)
has the faulting processors spin with their interrupts off; and a change
has to give it back at each of its ends, where the bar that exists
(`memory.bar`) ends by itself with the hold of G.

**A sequence count, entries by compare-exchange.** A change counts before
and after; a fault reads the count, reads the regions, writes its entry
and reads the count again. Readers never wait and never write a shared
word. Against it: a count alone cannot undo an entry. When the second
read differs, the change may already have passed the page, the fault's
entry is live, and another thread of the process may have a translation
of it: taking it back is a change of its own, with a flush and a wait.
And the regions are read while they are being written (a leaf frame may
have been freed and handed out). It is the fastest for a change and the
hardest to hold right. Not chosen: rightness first.

**A lock for each page table.** It serialises faults on one table only,
but it guards entries and not the regions, so one of the other two is
needed besides; and an entry here changes in one word, which a
compare-exchange does as well as a lock. Not chosen: it adds a lock and
removes none.

**Chosen: the first shape with its reading side split by processor.**
Each processor has a *mark*: the space it is making a fault in, without
G. A change *claims* the space: it names it in one word (`claimed`,
beside the bar that is there, `memory.bar`), then waits until no other
processor's mark names the space. A fault sets its mark, then looks at
that word. Faults do not keep each other out (each writes its own mark,
on its own cache line); what two of them could both write is one entry,
and that is a compare-exchange from empty. It is the order `memory.bar`
already has for a processor that comes into a space without the kernel
(one of the two sees the other), once more for one that is in it; a
claim ends with the hold of G, in the place where the bar does
(`letGo`), so no second place can forget it; and nothing a fault did has
ever to be undone. (A word of its own and not the bar itself: section 9,
1.)

## 4. The design

### 4.1 The mark and the claim

`marks[id]`, one word a processor on a line of its own: 0, or the address
of the loaded set (`Process.loaded`) of the space the processor is making
a fault in without G. `claimed`, one word beside `barred` and with its
three answers: 0, the address of one space's loaded set, or every space
(`EVERY_SPACE`).

**A fault without G** (processor `id`, interrupts off as in every entry):

1. `marks[id]` is set to the space's set by a locked exchange;
2. `claimed` is read (after the exchange: one of the two sees the other).
   When it names the set, or every space: the mark is cleared, the hand
   goes back to the stock (4.2), and the fault goes the old way;
3. from here to step 5 the regions, the break's bounds and the entries
   of the space are changed by nobody but faults like this one, and by
   the reaper, which writes only entries such a fault does not (below).
   The fault reads and writes what section 4.2 says, waits for nothing
   and takes no lock;
4. its last write to the space is made;
5. `marks[id]` is cleared.

**A claim** (`Process.claim`, by G's holder):

1. `claimed` is set as `memory.bar` sets `barred`: by a locked exchange
   to the set when it was 0, to every space when it named another set.
   When it names this very set already, this hold has claimed this space
   before, has waited, and the word has kept faults out of it since:
   nothing more is done;
2. in every other case, also when the word said every space before (a
   hold that claimed two other spaces has not waited for this one's
   marks: `mark.mlx`, EVERY_CLAIM_WAITS): for every processor of the
   loaded set but this one, while its mark names the set, the flushes
   asked of this processor are answered (`flushes.attend`), the holder's
   work word is looked at for the system's end as `smp.waitFlush` looks
   (4.10), and it looks again.

`claimed` is taken away where the bar is: when G is let go (`letGo`). A
hold that lets G go in its middle (a chunk unpacked on the way out)
claims again afterwards.

**When.** A claim comes before the hold's first write of a region, a
bound, an entry, a table or a count of the space, and before the read of
an entry that a write goes by. "Before its first write" alone is not
enough: `Space.map` writes over what is there without a look (its head
says why), so a page that was read as not there, then claimed for, and
then mapped goes over a page a fault without G made between the read and
the claim; the frame under it is lost with what a thread wrote to it
(`mark.mlx`, READS_AFTER_CLAIM). So the functions that read and then
write claim at their top or read again: `Process.fault` claims first
thing; `prepare` and `prepareRead` claim when they meet a page that is
not there, or one to make the process's own, and read its entry again;
`imagePage`, `filePage` and `mapShared` are reached only through those.

**Who has to claim**: G's holder for a space that a processor other than
its own may be in. Section 9, 2 lists every function that writes a
space, a region or a bound today, with its callers; in short: the old
way of a fault; the kernel's own faults for a call (`prepare`,
`prepareRead`, `prepareString`, `fetchString`, `ownPage`: where they
make a page or make one the process's own); `memory_map` (its usual path
is `Regions.insertDisjoint`, not `insert`), the fixed and the file
mappings, `mapShared`, reserve, unreserve and a card's or a device's
mappings (`Process.mapPage`); `memory_unmap`, a thread's end
(`unmapNow`), a drop of pages, `brk`; a branch (the parent's space:
before `Space.clone`, which today comes before the bar);
`spreadObjectPage` (other processes' spaces, one after the other). The
calls that begin a change today (`beginChange`, `narrowed`,
`breakForThread`: `reaches`) set the bar for a process with several
threads, as before; the claim is beside it, for every process. A space
that no thread runs in yet (a branch's child, a new program's space
before it is the process's) is its builder's alone and needs none, and
neither does `Process.load` for the bounds and regions it replaces: no
other thread of the process is on a processor by then (the replace ended
them and waited until none was leaving, and a thread leaves through the
kernel).

**Who writes without a claim: the reaper.** `Process.reap` (from the
first processor's tick for every process, and from the process's own
entries) ends a change that every processor answered: `Space.reapRange`
frees the frames of its held entries and writes those entries empty,
`Space.finishBreak` gives a page that is there its write bit. A fault
without G writes neither kind of entry: it writes an entry only by
compare-exchange from all zero, and a held entry is not zero (it keeps
its frame, `memory.Page.held`). An entry the reaper has written empty is
empty for good: the change is complete, no processor has a translation
of it. So the reaper needs no claim (`reap.mlx`). The count of changes is
a second line behind that: `changeCount` becomes 0 only after the
reaper's last write (`Process.finish`), and a fault that reads it as not
0 goes the old way.

What a claim costs: one atomic write of `claimed` a hold that claims
(and its plain store at the hold's end), and the loaded set read. A
process with one thread that claims its own space finds no other
processor in the set and looks at no mark; a claim of another process's
space (`spreadObjectPage`) looks at the mark of each processor that
process runs on.

**Model**: `probes/faults/mark.mlx`, `probes/faults/reap.mlx` (section
6).

### 4.2 The fault, step by step, and what another thread may see

Before the mark (no lock of the space, nothing of it read):

- **The hand.** The processor takes up to 19 cleared frames out of its
  stock into an array of its own (16 pages and a table of each of the
  three levels), clearing first what the stock has not cleared (4.5).
  With fewer than four the fault goes the old way. Other processors see
  nothing: the frames are in no table. A fault that is turned away, here
  or under the mark, gives its hand back to its stock before it asks for
  G: a processor waits for G, perhaps for long, with no frame in its hand
  (4.5, "Memory out").

Under the mark:

- `changeCount` not 0: unmark, the old way (which reaps the change when
  it is complete: `Process.fault` begins with that).
- The entry is read (the walk `Space.slotOf` makes). There and allowing
  the access: unmark, done. There and not allowing it, or held (not zero
  and not there): unmark, the old way. Empty is all zero, nothing less.
- What holds the address is found (the break, the stack, `regions.find`).
  Nothing, or not anonymous memory: unmark, the old way.
- **Tables.** For each level that is not there: a frame of the hand, and
  the entry above written by compare-exchange from empty. Lost: the frame
  stays in the hand (it is still clear) and the winner's table is used.
  What another processor's walk sees: no entry, or an entry to a table
  that is all zero.
- **Pages.** The faulting page, then the pages after it while they are in
  what holds the address, in the same page table, empty, fewer than
  `FAULT_AROUND` and the hand has a frame: each entry written by
  compare-exchange from empty to the frame, present, writable, the
  program's. The faulting page lost: another thread made it, done (if
  what is there does not allow the access, the access faults again and
  that fault finds it). A later page lost: the run ends there. What a
  thread in user mode sees: no page, or a page of zeros; never a frame as
  its last holder left it, because every frame in the hand was cleared
  before the mark. No processor holds a translation for an entry that was
  empty (a processor keeps none for an entry that is not present), so
  nothing is flushed, with tags or without.
- **The count.** The space's count of its own pages gets what was made,
  in one atomic add (4.6).
- Unmark.

After the mark: what is left of the hand goes back to the stock, as
cleared frames; the fault is counted for its processor; back to user
mode (`smp.backToUser`), without the way out's passes.

The run ends with the page table (today it goes on into the next one):
so a fault needs three tables at most, and a mapping gets one fault more
for every 2 MiB.

### 4.3 Two faults at once

On one page: both find the entry empty, both compare-exchange; one
wins, the other keeps its frame, which nobody saw. Both threads go on
with the same page.

On pages of one table that is not there: both make a table; one's entry
above wins, the other keeps its frame and writes its page into the
winner's table. Without the compare-exchange the second table would
replace the first, and with it the first thread's page, after that
thread may have written to it.

A fault with G (the old way) against a fault without: the first claims,
before it reads the entry, so it either waits for the second's mark and
then finds its page there, or the second sees the claim.

**Model**: `probes/faults/table.mlx`.

### 4.4 A table freed while somebody walks it

Does not happen, by a rule that is there: page tables are freed in one
place, `Space.destroy`, and that runs when the loaded set has no
processor but the caller (`Scheduler.settle`, `Process.awaitLeft`). A
processor that makes a fault has the space loaded, so it is in the set
from before the fault to after it. `awaitLeft` is called only when no
thread of the process is on another processor; a fault is always a
running thread's, so no processor is waited for that is itself waiting.

### 4.5 Frames

Today: one list threaded through the frames, the never-used rest of the
spans, a `u16` of holders a frame, all under G.

**Stocks.** Each processor has a stock: a small lock (S), up to 64 frames
as they came (`dirty`), up to 24 cleared (`clean`). A cleared frame is all
zero and has been in no table and under no pointer of the kernel since.
Taking and giving go to the processor's own stock, under its S, with or
without G.

**The list.** One lock (L) for the frames in no stock: batches of up to
32, and the spans' rest. A batch's first frame holds the addresses of the
others and the next batch; the others are not touched. A stock that is
empty takes one batch (or the next 32 frames of the spans); a stock that
is full gives one. So a frame is not read to be taken nor written to be
given back, and L is held for one batch's link, not for 32 frames.

**Clearing** is made by the processor that will use the frame, on frames
that are in its hand, under no lock, before the mark, with ordinary
stores (`rep stosq`): the locked exchange that links the frame, or lets
its stock's lock go to a taker, then puts them before every other
processor's read. A clearing that writes around the cache would need a
store fence before the frame leaves the hand.

**Bounds.** 88 frames (352 KiB) a processor in its stock, 19 in its hand
for the length of a fault.

**Memory out.** Who finds its stock and the list empty takes from the
other processors' stocks, each under its S (it holds none of its own
meanwhile), and looks again when a batch moved since it began (a count
of moves, under L). What it takes there goes into its hand, not into its
own stock: it holds one S at a time.

"Out" is an answer with a price: for a fault it is the program's end
(`Space.back` fails, `Process.fault` answers false, and the program is
told as for a mistake of its own), for a call `no_memory`. So it must
not be said while frames are only on their way. A fault without G never
says it: with too few frames it gives its hand back and goes the old
way. `allocate` says it, under G, and only after a look at the list and
at every stock during which (a) no batch moved, (b) no stock's count of
takes and gives moved (each stock counts them, under its S), and (c) no
processor said it has frames in its hand (a word each processor sets
before it takes the first and clears after the last went into a table or
back). While (c) is not so it looks again, answering flushes: a
processor with a hand waits only for S and L, never for G, so that ends.
Then no frame is in a stock, in the list or in a hand: memory is out as
it is today. (a) is `stock.mlx`'s; (b) and (c) are not in a model yet:
section 9, 8.

**The counts of holders** stay as they are, plain and under G, through
F1 to F3: a first touch takes a frame nobody else holds, sets its count
to 1 while the frame is in its hand, and frees none, so no count is
written from two sides (section 9, 6). They become atomic with F5 and
not before: one more by a compare-exchange that refuses at the most, one
less by an atomic subtraction whose result says whether the frame is
free; a copy-on-write break without G lets a hold go while a space that
shares the frame is changed under G on another processor. `reclaim` then
needs a path of its own: it frees a frame whose count is 0, which
`free` takes today and a subtraction would turn into 65,535 holders.

**Free memory** (`system_info`, Pulsar, a volume's trim): the spans' rest,
the list's frames and every stock's, read under L. A batch moves between
a stock and the list under both locks, S first, so it is never in
neither. Frames in a hand count as taken. With nothing running the
figure is exact, as the tests that compare it before and after need.

**Unchanged for their callers**: `allocate` (a cleared frame: one of the
stock's, else one cleared now), `allocateUnzeroed`, `allocateContiguous`
(from the spans, under L; since 2026-12-30 out of the list when no span
has a piece that long: section 10.8), `reclaim` (a page of the boot archive joins
the caller's stock), `share`, `free`, `holderCount`.

**Model**: `probes/faults/stock.mlx`, `probes/faults/holders.mlx`.

### 4.6 Accounting

- **A space's counts** (the words in its PML4, `Space.COUNTS`): a fault
  without G adds once, atomically, under its mark; everybody else writes
  them under a claim, as plain as now; they are read as single words.
- **A process's limit**: there is none today. When there is one, it is a
  compare-exchange on the same word before the entries are written, with
  what was not used given back.
- **The kernel's counters**: faults without G are counted by processor
  (`counters.Each`, as the calls on words are): how many, how many found
  their page there, how many a bar sent the old way, and their cycles
  from the entry to the return. `counters.all().pageFaults` becomes the
  sum. `system_info` gets the words, `sysinfo` a line, and the spec's
  call 52 its text, in step F3.
- **(P)**: "a fault's cost" in `tools/check_brix_passes.sh` is the cycles
  G was held for faults by the number of such holds. After F3 the holds
  are the rare faults alone, which cost more than the average did. The
  figure to hold is all faults' cycles by all faults; the script and its
  record are the owner's, and F3 says what to change.

### 4.7 A fault that is the program's mistake

It goes the old way before anything was written: the address nothing
holds and the write that is not allowed are both found before the first
compare-exchange. The fault's address (CR2) is as it was: the path takes
no fault of its own (it reaches memory through the kernel's view only;
one would stop the kernel as any fault without G does). So the crash
report, the event and the signal are made by the code that makes them
now, from the same frame.

### 4.8 What is not touched

Chunks of packed files (claimed, unpacked on the way out, slept for), the
archive's reclaim, memory objects, files' pages, held entries and the
changes, tagged translations: all on the old way. The thread table is not
read or written by a fault without G (its thread stays the running one of
its processor), so its audit and that audit's cost are what they are.

### 4.9 The order of the locks

G, B (a word's bucket), H (the deadline heap), Q (the ready queue), **S
(a stock: never two at once), L (the frames' list)**, a processor's
ranges to flush last. S and L are held for a few words and wait for
nothing but, under S, for L.

The mark is no lock: nobody but G's holder waits for it, and a marked
processor waits for nothing. A claim's wait is made with G and whatever
else the holder has but S and L (the frames' code never claims).

### 4.10 Can it stand still

- **The claim's wait.** It waits for marks; a marked processor runs
  straight to its unmark: no lock, no wait, interrupts off, and a fault
  of its own would stop the kernel. So the wait ends, after at most one
  marked stretch of each other processor.
- **Flushes.** Who waits for a flush's answers (`smp.completeFlush`, with
  G; `trap.mlx`'s `held`, without) waits for processors that answer in
  every wait of theirs. The claim's wait answers; a fault without G waits
  only for S and L, which answer (`spin.mlx`), and its marked stretch is
  bounded. A fault holds nothing that an answer invalidates: it uses no
  translation, and the tables and regions it has pointers into are kept
  by the loaded set and by its mark, not by the flush.
- **The bar.** It is set by the holds that set it today, and a processor
  that comes into the space without the kernel sees it and stays out, as
  today. A claim alone does not keep it out: it comes in, and its first
  fault there sets its mark and sees the claim. The claim's wait reads
  the loaded set after `claimed` was set; a processor that enters the
  set after that read marks later still, so it sees the claim too.
- **A flush completed in place** (`smp.completeFlush`, G kept): among
  the places a processor asked can be at, one more that answers soon: a
  fault without G, which runs to its return with interrupts off and takes
  the interrupt there.
- **`awaitLeft`.** 4.4.
- **The kernel's own fault inside G.** It is G's holder: it claims, its
  own mark is never set (a fault without G clears its mark before it
  asks for G).
- **An interrupt in a fault.** There is none: interrupts are off from the
  entry to the return; a non-maskable one is only noted.
- **A processor that is stopped or stands still.** A processor stops for
  the system's end (`smp.stopHere`) and stands still for a hold
  (`smp.holdHere`, up to a minute) only where it takes the interrupt for
  it, which is masked from the fault's entry to its return, and in its
  waits for G and for a flush (`take`, `waitFlush`), which look at what
  the holder is at. A mark, an S and an L are held only with interrupts
  off and never across one of those waits (the mark is cleared and the
  hand given back before G is asked for; the waits for S and L do not
  look for the system's end). So whoever ends the system or holds the
  others finds no mark set and no stock or list taken: its claims and its
  frames go on. The other stop is the kernel's own fault (`trap.mlx`'s
  `stop`), also one in a marked stretch: that processor waits for no lock
  and reports; a holder of G that waits for its mark would spin for good,
  as one that waits for a small lock of a stopped processor does today,
  so the claim's wait looks for the end as `waitFlush` does and stops.
- **A processor a machine under this one takes away** in its marked
  stretch (QEMU, any hypervisor) has G's holder spin until it is back, as
  for a small lock's holder today.

### 4.11 Interrupts off, for how long

A fault without G: the clearing of as many frames as the fault before
used (16 pages and at most 3 tables), the marked stretch (a region
found, at most 3 and 16 compare-exchanges), and two or three short holds
of S and L. That is what a fault does today with the interrupts off, less
the wait for G and the way out's passes. A claim adds to its hold at most
one marked stretch, without any clearing, of each other processor in the
space.

### 4.12 The audit

Two cheap looks join the audit that `system_info` makes at most every
`AUDIT_EVERY`: a processor whose mark names a set it is not in, and a
stock above its bounds. The first goes by a count each processor keeps
of its faults without G, as the loaded sets' audit goes by `switching`:
the count read, the mark, the set, and the count again; said only when
the count did not move. (The mark read twice is not enough: between the
two reads the processor may end the fault, leave the space, come back
and fault again, and the audit would say what is not so; a machine under
this one can make that pause as long as it likes.) The kernel says once
"brixOS: the audit of the threads found" as for the others.

And the functions that write a space check in the tests' kernel that a
writer did not forget its claim: a failed test, not a rare crash. `Space`
has only its root, no loaded set, so the check is: the caller holds G,
and either `claimed` is not 0 or no other processor's loaded space
(`memory.activeOf`) is this one's serial number. `reapRange` and
`finishBreak` are not checked (4.1), nor is a space before it is loaded
anywhere. It catches a claim forgotten, not a read made before the claim
(4.1, "When"): that is held by where the claims stand, and by the test
`touch-call` of section 7. The regions' writers are checked the same way
where `Process` calls them (they do not know their process).

### 4.13 Copy on write, and pages of files (b)

**A copy-on-write break of a process alone in its space** (one thread,
none still leaving, no tag kept elsewhere: what `Process.reaches` asks)
comes out simply once frames are free of G: under the mark, the count of
holders is read; at 1 the entry gets its write bit in place; else a
frame of the hand is filled with the page's bytes, the entry is
compare-exchanged to it, and the hold of the frame before is let go.
Nobody else has a translation to drop. It is step F5. The count read as
1 cannot grow: only a holder adds a hold, and the one holder is this
entry, which is written under the mark (`holders.mlx`). What it needs
besides, each a condition of F5 and none of F3: the holders' counts
atomic (4.5); `threadCount`, `leaving` and the space's tagged holders
read without G (each can only be read as "not alone" too often); the
entry there, so the compare-exchange is from the value read and may fail
for a bit the processor itself set in it (accessed, dirty): then the old
way; and the count of a file's page moved to the process's own
(`Space.changed`) by atomic adds.

**It stays under G for a process with several threads**: there the frame
before must be kept until every other processor dropped its translation,
which is a change with a slot, a number, interrupts and a wait
(`Change.BREAK`), and all of that is G's.

**Pages of packed files and of files stay under G**, also when they are
in memory already. Not because of the entry: because finding the frame
reads the archive's store or the file tree's tables, which G guards and
which change under it (a chunk published, a file cut or written), and
either can end in a sleep or an unpacking. They are most faults by count
(13,186 of 15,438 in the workload of 1.1) but a third of the
instructions, and nothing was measured that says they hold G long with
several processors. They are named as a later step, not designed here.

## 5. The rules, and where each is held

1. **Mark, then claim read.** A fault without G sets its mark by a
   locked instruction and reads `claimed` after it. (The new
   `faults.mlx`.)
2. **Claim, then marks.** A claim sets `claimed` by a locked instruction
   and reads the marks after it. (`Process.claim`.)
3. **A claim waits** until no other processor's mark names the space, at
   every claim but one that finds its own set named already; never less
   because the word names every space.
4. **The mark is cleared last**: after the fault's last write to the
   space. A fault that is turned away clears it, and gives its hand
   back, before it asks for G.
5. **Under G a space is written only after a claim**: its regions (every
   writer of `Regions`, and every record written through a pointer into
   one), the break's bounds, entries, tables, counts. Not its builder
   before any thread runs in it, and not the reaper (rule 7).
6. **What was read of an entry before the claim is read again after
   it.** (`Process.fault` claims at its top; `prepare` and `prepareRead`
   read again.)
7. **Without G an entry is written only by compare-exchange from all
   zero**, and only under the processor's mark. A held entry is not
   zero; the reaper writes, without a claim, held entries and a break's
   entry that is there, and nothing else.
8. **`changeCount` becomes 0 after the reaper's last write**
   (`Process.finish`), and a fault that reads it not 0 goes the old way:
   a second line behind rule 7.
9. **Cleared before linked**: a table before the entry above names it, a
   page's frame before its entry is written; both before the mark, with
   stores that the linking exchange orders.
10. **The loser keeps its frame** and gives it back.
11. **Tables are freed with the space, and the space when its loaded set
    is empty** (`Space.destroy`: as it is).
12. **A fault that cannot be made goes the old way before it wrote
    anything**; whatever it wrote is right for the space.
13. **A marked processor waits for nothing and takes no lock; a mark, an
    S and an L are held only with interrupts off and never across a wait
    for G, for a flush or for a hold.** So no processor stops or stands
    still with one. The claim's wait looks for the system's end.
14. **Holders are written under G alone** until F5; from F5 on they
    change atomically, and the last one's subtraction frees.
15. **A batch moves under S and L**, S first; free memory is counted
    under L; what is taken out of another processor's stock goes into the
    hand.
16. **"Out" only after a look at the list and every stock in which no
    batch moved, no stock's count moved, and no processor had frames in
    its hand**; a fault without G never says it.
17. **Order**: G, B, H, Q, S, L, ranges; S and L are not held in a
    claim's wait.
18. **A claim ends with the hold of G** and is made again after G was
    let go.

## 6. The models

`probes/faults/`, built and run by `probes/faults/run.sh` as
`probes/g4/run.sh` runs gate G4's: each is a small machine of processors
whose every interleaving is explored (the explorer is G4's, word for
word), with the rules as proposed and with each rule taken away. A model
passes, and exits 13, when the first shows nothing and every other is
caught. Run on 2026-12-30: all five pass, in under a second together.
The memory model is sequential consistency; an order that a store buffer
could break is the variant with the two steps the other way round.

**`mark.mlx`**: a change (an unmap, then a map at the same place) against
two faults of one page.

```
every rule: states 799, depth 31, found nothing
    (a claim waited for a mark in 216 steps tried)
MARK_THEN_BAR off, one fault:  a page made under a mapping that is gone
MARK_THEN_BAR off, two faults: an entry written over
BAR_THEN_MARKS off:            a page made under a mapping that is gone
WAIT_MARKS off:                a page made under a mapping that is gone
UNMARK_LAST off, one fault:    a page made under a mapping that is gone
UNMARK_LAST off, two faults:   an entry written over
ENTRY_BY_CAS off:              an entry written over
OLD_WAY_CLAIMS off:            an entry written over
DIVERT_UNMARKS off:            a deadlock
READS_AFTER_CLAIM off:         an entry written over
every rule, two other spaces claimed first: states 937, found nothing
EVERY_CLAIM_WAITS off:         a page made under a mapping that is gone
```

The last three are the attack's (section 9, 3 and 4): a fault with G
that reads the entry before its claim; and a hold that claimed two other
spaces first, so that the word names every space when it comes to this
one, with the wait and without.

"A page made under a mapping that is gone" is the page that would
otherwise show its old bytes in the next mapping of the address.

**`table.mlx`**: two faults on pages of one table that is not there, and
a thread in user mode that reads both pages.

```
every rule: states 1539, depth 22, found nothing
    (a fault found the other's table there in 171 steps tried)
TABLE_BY_CAS off:        a thread's page is not where it touched it
TABLE_CLEARED_FIRST off: a table read that was not cleared
PAGE_CLEARED_FIRST off:  a page read that was not cleared
LOSER_GIVES_BACK off:    a frame nobody has
```

**`stock.mlx`**: a processor gives a batch back, another wants a frame
and has none, a third counts the free memory.

```
every rule: states 183, depth 18, found nothing
    (B looked again in 10 steps tried)
TAKES_ELSEWHERE off:                  memory said to be out with a frame free
LOOKS_AGAIN off:                      memory said to be out with a frame free
MOVE_UNDER_BOTH off, a frame wanted:  memory said to be out with a frame free
MOVE_UNDER_BOTH off, the count:       free memory counted wrong
COUNT_UNDER_LIST off:                 free memory counted wrong
```

**`holders.mlx`**: a copy-on-write break in one space against a branch
and two ends in the other that shares the frame.

```
every rule: states 27, depth 6, found nothing
    (P found the frame its own in place in 2 steps tried)
DROP_ATOMIC off:  a frame freed that an entry names
SHARE_ATOMIC off: a frame nobody names and nobody freed
```

**`reap.mlx`** (the attack's): the reaper, with G and no claim, against
a fault on the page whose held entry it lets go.

```
every rule: states 45, depth 12, found nothing
    (the fault found the count not 0 in 5 steps tried)
CHANGE_COUNT off:                    found nothing
COUNT_LAST off:                      found nothing
HELD_NOT_EMPTY off:                  found nothing
HELD_NOT_EMPTY and CHANGE_COUNT off: a frame lost or freed twice
HELD_NOT_EMPTY and COUNT_LAST off:   a frame lost or freed twice
```

Here a rule taken away alone is meant to find nothing: either of the two
lines (a held entry is not empty; the count of changes) carries the
reaper's freedom from a claim, and only with both gone the held frame is
lost. The design stands on the first and keeps the second.

The whole outputs, with the steps that lead to each fault, are the
`.txt` files beside the models.

**What the models do not cover**: more than two faults and one change at
a time; the levels above the page table (the same step once more);
faults in the other spaces one hold claims; the clearing's bytes
themselves; the frames in a hand when memory is out (rule 16's second
and third condition); a processor stopped or held (rule 13: argued in
4.10, not explored); anything of the old way but its claim, its read and
its one write; and everything a model of one memory order cannot: the
processor's own writes of accessed and dirty bits, its walks, what it
keeps of a translation (section 9, 9 argues those from the processor's
rules, no model does). They are models of the rules, not of the code:
the code is held to them by the tests of section 7.

## 7. The steps

Each is one commit that can be tested alone; none needs the next.

**F0. A page is cleared by words.** `Bytes.fill`: zeros of 512 bytes and
more by `rep stosq`. One function. Tests: the kernel's host tests (722,
723, 925, 926, 930 to 936), `tools/check_brix.sh`, the bench. Its gain
(1.1, 1.2) is QEMU's and `-icount`'s; on the owner's machine the two
forms are to be timed once (a loop in a test program is enough), and the
faster one kept. A page's copy (`copyWords`, `rep movsb` too: a
copy-on-write break) is the same question and was not measured.

**F1. Frames without G.** (a) The list under L, the holders' counts as
they are: no caller changes. (b) The stocks, the batches, the cleared
part, taking elsewhere, "out" by rule 16, free memory under L. Where one
hold frees many frames (`Space.dropRange`, `reapRange`, `destroy`) the
stock is taken once for the run, not once a frame: an S a frame is two
atomic writes on a path that has none today, 8,192 times for the
bench's unmap. Tests: a new host test of
the frames alone (every frame handed out once; a stock's bounds; a batch
out and in; taken elsewhere when the list is empty; "out" when all are
gone and not before, also with frames in another processor's hand; free
memory the same before and after any sequence; a cleared frame is zero;
`reclaim` of a page with no holder); 722 (reclaim), 925, 930, 931 (the holders'
audit), 904 and 907 (free memory compared at many places). The bench:
`memory_unmap` no longer writes every frame; nothing else should move.

**F2. The mark and the claim, with no fault that sets a mark.**
`marks`, `claimed`, `Process.claim` at every writer of section 9, 2 (the
table there is the list; it was made with `mlx-codemap callers` of every
function of `Space` and of `Regions` that writes, `insertDisjoint`,
`split` and `makeRoom` among them, and with a search for records and
bounds written in place), the claims at the top of the functions that
read first (4.1, "When"), the check of 4.12 in the tests' kernel, the
audit's two looks. Behaviour is what it was: no mark is ever set. Tests:
930 to 936, `tools/check_brix_waits.sh`, `check_brix_smp.sh`,
`check_brix_threads.sh 4`; a planted writer without its claim fails the
check, for a writer of an entry and for one of a region; (P)'s call cost
(one atomic write more for a call that changes a space: to be said, not
hidden); the bench's `pair`, in turns with the trunk: a claim must not
show there (section 9, 1).

**F3. First touches of anonymous memory without G.** `faults.mlx` (the
path of 4.2), asked by `trap.mlx` before it takes G, as `words.call` is;
`Space`'s compare-exchange mapping; the counters, `sysinfo`'s line, the
spec's call 52; what `check_brix_passes.sh` should count (4.6). Tests,
as cases of `threadtest` run by `tools/check_brix_threads.sh` at 1, 2
and 4 processors:

- `touch`: N threads map and write their own pages; every page reads
  zero before its first write; the process's count and the free memory
  are what they were after the unmap;
- `touch-one`: N threads touch the same pages at once; what one wrote
  every other reads (one page, not two);
- `touch-unmap`: threads touch pages while another maps, unmaps and maps
  again beside them and over them, each page filled before it is given
  back: a new mapping never shows what was written before;
- `touch-branch`: faults while another thread branches; the child's copy
  is whole;
- `touch-end`: a process ended from outside while its threads fault; its
  memory comes back;
- `touch-call` (the attack's, for rule 6): threads touch fresh pages
  while others hand the same pages to calls that write them (a read into
  the page, a clock written into it): what the call wrote, or what the
  thread wrote, is there afterwards, never a page of zeros over either;
- `touch-replace`: a thread replaces the program (`process_replace`)
  while the others fault: the new program starts, the old memory comes
  back;
- `touch-drop`: threads touch pages of a mapping while another drops
  pages of it in place and unmaps beside it, so that changes wait: no
  page shows what it held before the drop, and the count of faults that
  went the old way for a change is said;
- four processes at once, each as `touch`.

A host test of the path's steps: a mark set makes a claim wait; a bar
sends the fault the old way with nothing written; the loser of each
compare-exchange keeps its frame. And the lines that must never appear
in a serial log, with the two of 4.12.

The aim is tested here: `touch` with four threads against one, medians
of several runs taken in turns with the trunk.

**F5. A copy-on-write break of a process alone in its space** (4.13),
with the holders' counts made atomic first, as a commit of its own that
changes nothing else (931's audit of the holders, 925, 930, the bench:
what the locked instructions cost an unmap is said).
Tests: a parent and a child that both write every shared page, four such
pairs at once; 931's audit of the holders; free memory. To be built when
F3's figures are in, and only if faults with G still show in them.

Not a step of this plan: pages of packed files and files that are in
memory (4.13).

## 8. What is expected, what is not shown, what gets worse

**Expected, not shown.** After F0 and F3 one thread's `touch` is faster
than the trunk's (F0 alone: 3.3 times, QEMU's own; F3 takes off the lock,
the way out's passes and the list's reads). Four threads: what stays
under G in the bench is `memory_map` and `memory_unmap`, a tenth of one
thread's second after F0 and less after F1 (no write a frame), which
bounds four threads at about three times one. That is an estimate from
shares measured on the trunk, under QEMU, on a shared host, and with one
thread: section 9, 10 says why four threads leave more under G than
that tenth, and why 2.5 is not safe. Four
processes: the same, without the claim's meeting (each process is alone
in its space). A fault with one processor: 4,283 instructions after F0
against the 9,170 to hold; F3 should lower it further (no lock, no way
out), but the figure changes its meaning (4.6).

**Not shown at all.** Anything on a real machine. Which form of clearing
is faster there. Whether the stocks' and the list's sizes are right.
Whether the space's counts, which lie in the PML4 beside the entry of
the kernel's half, make a line that the faulting processors of one
process pass around to a cost that shows (if so: the counts move to a
line of their own).

**What gets worse, or may.**

- Every hold that changes a space, or makes a page for a call, sets and
  clears `claimed`, also for a process with one thread: an atomic write
  and a plain one of a word all faulting processors read.
- Every change of a threaded process that waits for other processors
  (an unmap, a drop in place, a thread's end, a branch) sends the
  process's first touches the old way until it is reaped, and the reaping
  is G's: at least the next first touch takes G for it.
- While a hold of G has a space claimed, the faults of its other threads
  go the old way and wait for G. A threaded program that maps and unmaps
  all the time, or that takes many faults of the old kind, has its first
  touches behind G for those moments, as today always.
- Up to 88 frames a processor rest in its stock, and are found only by
  who takes elsewhere.
- Free memory as it is told is short by the frames in hands (up to 19 a
  processor) for the length of a fault. "Out" is not said for them (rule
  16), at the price of a count every take and give and a word every
  fault.
- A mapping gets one fault more for every 2 MiB (the run ends with the
  table).
- The fault's figure of (P) has to be counted anew.

## 9. What the attack found

The design was read against the code on 2026-12-30 by a second reader
whose task was to break it: every function that reads or writes a
space's regions, tables, frames or holders today and leans on G without
saying so, the schedules between them, what the models leave out by
their making, and what a processor does on its own. What follows is what
that changed in sections 2 to 8, and what it looked at and left. Nothing
of F1 to F3 exists, so each finding is a reading of the code or a
schedule in a model; the one measurement is in 10.

### 1. The claim is not the bar (changed: 3, 4.1, 4.10, rules 1 to 3)

The design set `memory.bar` for every claim. The bar does more than turn
faults away: `Space.load` answers `BARRED` to a processor that switches
to a thread of the space without the kernel (the idle loop's way to a
thread, a call on a word: `words.mlx`'s `Way.BARRED`), and that
processor then takes G (`trap.mlx`'s `finishWord`). Today only a change
of a process with several threads sets it (`Process.elsewhere`). With a
claim at every old-way fault, at every page `prepare` makes and at every
map, a threaded program whose threads fault on pages of files (most
faults by count, and they stay under G) would send its own switches
without the kernel behind G all the time: the gain of step 27 for
exactly the programs it was made for, and the first weak place (a pair
of threads on one word) made worse by the cure of the second. A hold
that claims two spaces would do it to every process at once.

A claim needs none of that. It guards against faults without G, and a
processor that comes into the space while it is claimed is harmless
until it faults, when it sets its mark and reads `claimed`. So the claim
has a word of its own with the bar's order and the bar's end, and the
bar stays what it is. Not measured: nothing is built; F2 holds it to the
bench's `pair`.

### 2. Who reads and writes a space today, and what each leans on

Made with `mlx-codemap callers` and `refs` of every function of
`memory.Space`, `memory.Frames` and `regions.Regions`, of
`Process.space`, and a search for bounds and records written in place.
No function outside `process.mlx` and `memory.mlx` writes an entry: the
calls, the Linux layer, the card and the devices all come through
`Process`. All of it runs under G today but `words.mlx`'s `reach`.

**Writers that must claim** (the space is the caller's own unless said):

| function (`process.mlx`) | reached from | writes |
|---|---|---|
| `fault` | `trap.mlx` `handle` (a program's fault, and the kernel's own on a program's page) | entries, tables, counts; reads regions, bounds, the entry first |
| `prepare`, `prepareRead`, `prepareString`, `fetchString` → `makePage`, `ownForKernel`, `completeHeld` | about 130 places a call is handed memory (native calls, the Linux layer, `trap.mlx`) | a page made, a page made the process's own; reads the entry first |
| `ownPage` → `ownForKernel` | `gpucalls.mlx` `pin` | a copy-on-write page made the process's own |
| `breakForThread`, `ownForKernel` → `Space.breakAt`, `breakPage`, `finishBreak` | `fault`, `prepare` | an entry there replaced, a count moved, a frame freed |
| `sharedPage`, `imagePage`, `filePage`, `mapImage` | `fault`, `makePage` | entries of pages of objects and files, around the faulting one too |
| `mmapAt` → `Regions.insertDisjoint`, `place`, `mapFixed` | `memory_map` (`native/calls.mlx`), Linux `mmap` | a region; with a fixed place, pages dropped |
| `mapFile` | `native/nodes.mlx` `mapTo` | a region |
| `reserveAt`, `reserve`, `placeNext`, `unreserve` | `native/calls.mlx`, `gpucalls.mlx` `mapMemory`, `nodes.mlx` `mapDevice` | a region, pages dropped |
| `mapPage` → `Space.map` | `gpucalls.mlx` `mapMemory`, `nodes.mlx` `mapDevice` | entries and **tables** of a reserved region |
| `mapShared` | `native/timers.mlx` `mapObject` | a region and its entries |
| `munmap`, `unmapNow`, `dropPages` → `removeRange`, `giveBack` → `Space.dropRange`, `release`; records written through `regions.at()` and `find()` | `memory_unmap`, a thread's end (`native/threads.mlx` `exit`), Linux `munmap` and its drop in place | regions cut, split, moved; entries dropped or held; frames freed |
| `brk` | Linux `brk` | `breakEnd`, pages dropped |
| `forkFrom` → `Space.clone` (`shareTable`), `narrowed` | `Scheduler.fork` (Linux `fork`, `native/processes.mlx` `branch`) | the **parent's** entries narrowed, its frames held once more |
| `spreadObjectPage` | `native/objects.mlx` `spreadMade`, for every process that maps the object | **other processes'** entries |

What the design's own list for F2 would have missed: `insertDisjoint`
(the usual path of `memory_map`, the very call the bench's threads make
beside each other's faults; with it `split` and `makeRoom`, which move
records between leaf frames and free one), the three records
`removeRange` writes in place, `breakEnd`, and that `mapPage` writes
tables: a card's mapping lies in a region of its own, but its page
table's entry in the directory above is the one a fault without G next
to it writes by compare-exchange, and `Space.next` stores over it.

**Writers that need no claim, and why**: `Process.load` (bounds and
regions replaced before `awaitLeft`: the replace ended the other threads
and slept until `leaving` was 0, and a thread that was ended on another
processor leaves through the kernel, so none is in a fault); the builder
of a space nobody runs in (`loadSegments`, `buildStack`, `Elf.copy`,
`adoptObjects`, the child's side of `clone`); `releaseMemory` and
`Space.destroy` (`Scheduler.settle`, `freeAllButRunning`: the loaded set
is empty, and a fault without G is a processor in it); the reaper (3).

**Readers under G that take what they find**, and are right with first
touches beside them because a first touch only turns an empty entry into
a page of zeros that nobody has written: `pageState` (the Linux
layer's `residency`), `regionOf` and `translate` (`memory_region`), `Space.holds`
(`process_list`, for every process: single words), `anyPage` and the
regions' look in `brk` and `mapFixed` (addresses no region holds yet, so
no fault makes a page there), `unpacksFirst`, `changeAt`, `pin`'s look
after `ownPage`. None reads another process's memory through its frames:
there is no call that does. With F5 an entry that is there changes
without G, but only in a process alone in its space, whose one thread is
then in the fault and in no call.

**The reader without G**: `words.mlx`'s `reach` walks the tables of its
own space with interrupts off and uses the frame; it leans on held
entries and on its processor's unanswered flush, both untouched. It
reads tables linked by compare-exchange (whole words) and goes the old
way for a page that is not there.

**Frames**: every caller of `allocate`, `allocateUnzeroed`,
`allocateContiguous`, `share`, `free`, `reclaim`, `holderCount` and
`freeBytes` (the files and their tree, the volumes, the archive's store,
memory objects, pipes, channels, descriptors, the regions' own frames,
the drivers, `smp.mlx`) runs under G, the devices' interrupts included.
None looks into the free list itself. They keep their contracts in F1;
what changes for them is 6 and 8.

### 3. The reaper writes without a claim (changed: 4.1, rules 5, 7, 8; `reap.mlx`)

The design said both that an entry is written under G only after a
claim, and that the changes' reaping, from the first processor's tick
for every process, claims nothing and writes only `changeCount`. It
writes entries (`reapRange`, `finishBreak`). The contradiction is
resolved the cheap way: the reaper stays without a claim (a claim each
tick for every process with a change would turn away the faults of all
of them), and what makes that right is said: it writes held entries and
a break's entry that is there; a fault without G writes only entries
that are all zero. `reap.mlx` shows that this alone is enough, that the
count of changes alone is enough too, and that with neither the held
frame is lost. The count stays as a second line; its price is in 8.

### 4. Two schedules in `mark.mlx` (changed: 4.1 "When" and step 2, rules 3 and 6)

- **Read, claim, write.** "A claim before the first write" lets a
  function read the entry first, as `Process.fault` and `prepare` do
  today, and `Space.map` writes over what is there. The model's old way
  read after its claim, so it could not show this; with the read first
  it finds an entry written over in 103 states.
- **The third space of a hold.** `memory.bar` answers "every space" from
  the second space on and returns at once when it finds that. A claim
  that took "every space" for its own would not have waited for the
  marks of a space it comes to third (`spreadObjectPage` goes through
  every process that maps an object). Shown with the wait (937 states,
  nothing) and without (a page under a mapping that is gone).

### 5. A processor that is stopped or stands still (changed: 4.10, rule 13)

Looked at: `smp.stopOthers` (the system's end, `power.mlx`),
`smp.holdOthers` (a display's mode: the others stand still for up to a
minute), the kernel's own fault (`trap.mlx`'s `stop`), a non-maskable
interrupt (only noted when it meets the kernel). The first two reach a
processor by a maskable interrupt or in its waits for G and for a flush,
so a mark, an S or an L is never left behind, if the rule is kept that
none of them is held across those waits; the design had the mark's half
of it and not the hand's or the stocks'. The kernel's own fault can
leave a mark for good: the claim's wait looks for the end as
`waitFlush` does. Not modelled.

### 6. The holders' counts stay plain until F5 (cut from F1; changed: 4.5, 4.13, rule 14, steps)

F1 made every `share` and `free` a locked instruction. Nothing in F1 to
F3 writes a count from two sides: a first touch takes fresh frames and
frees none. The atomic counts are F5's need alone, and F5 is built only
if its figures ask for it, so they moved there: 8,192 locked
subtractions less for the bench's unmap, and one danger less in the step
that everything else stands on. Found on the way: `reclaim` frees a
frame whose count is 0, which an atomic subtraction would take to 65,535.

### 7. F5 is kept, with what it really needs (changed: 4.13)

"Comes out simply" was too kind: beside the atomic counts it reads
`threadCount`, `leaving` and the tagged holders without G, and its
compare-exchange is on an entry that is there, where the processor
writes accessed and dirty bits itself. Each is said now. It stays a
later step.

### 8. Memory out (changed: 4.2, 4.5, rules 4, 15, 16)

The design accepted that "out" is said while up to 19 frames a processor
are in hands. For a fault, "out" ends the program. And a fault that was
turned away could wait for G, behind a long hold, with its hand full.
Now: the hand goes back before G is asked for; frames taken out of
another processor's stock go into the hand (one S at a time, said
outright); and "out" is said only after a look in which no stock's count
moved and no processor had a hand. The last two conditions are argued
(4.5) and in no model: `stock.mlx` has batches, not hands. That is open.

### 9. The processor itself (looked at; changed: 4.2, 4.5, rules 7, 9)

- **Store buffer.** The mark and the claim are locked exchanges, each
  read after its own. Everything else may be a plain store, because each
  is read only after a later store of the same processor was seen (the
  unmark after the fault's entries, the claim's end after the change's
  writes, G's release after both), and a processor's stores reach memory
  in their order.
- **Walks.** Another processor's walk, also one made ahead of its
  program, reads whole entries: nothing, or a table that was cleared
  before the exchange that linked it. A table is never freed while its
  space is loaded anywhere (4.4), so what a processor remembers of the
  levels above stays true.
- **Translations kept.** A first touch changes only an entry that was
  all zero, and no processor keeps a translation of that: with tags or
  without, nothing is to drop, and the space's count of changes is not
  moved. This needs "empty" to be all zero, not "not there": a held
  entry is not there, and translations of it are still kept. The design
  said "empty" and meant it; it is a rule in words now.
- **Accessed and dirty bits.** The processor writes them into entries
  that are there, by locked operations. F3 writes only entries that are
  not there. The old way rewrites entries that are there with plain
  stores and can lose a bit, as today (the kernel reads neither bit).
  F5's exchange can fail for one: the old way then.
- **String stores.** The clearing's stores are ordered before the
  exchange that links the frame. A clearing that writes around the cache
  would not be.

### 10. The estimate (changed: 8)

One run each on the trunk (8684a62d7), four processors, `touch` alone
for four seconds, a shared host (load 1.4), QEMU's time:

| | 1 thread | 4 threads |
|---|---|---|
| pages a second (four figures) | 84,700 to 88,800 | 76,100 to 82,700 |
| G held by calls: cycles, times | 431 million, 509 | 279 million, 565 |
| G held by faults: cycles, times | 7,761 million, 21,983 | 8,206 million, 20,310 |
| G held by interrupts | 70 million | 166 million |
| changes that asked other processors | 1 | 47 |

With four threads an unmap holds G for less, not more: the entries it
drops are held, and their frames are freed later by the reaper, inside
a fault's hold or the tick's, where `sysinfo` counts them as fault and
interrupt time. So the tenth that the estimate rests on was measured
where the freeing is in the call; with threads the same work is under G
twice over (the pass that holds, the pass that reaps) and in other
columns. How much that is was not separated: F2 should count the
reaper's cycles. Besides: while one thread's unmap has the space
claimed, the other three threads' first touches wait for G (what the
old way costs them is the fault they would have made anyway), and each
change sends at least one more first touch the old way (rule 8). By a
count of shares alone four threads come to between 2.5 and 3 times one;
the aim of 2.5 has no margin, and it is QEMU's time either way.

### 11. Looked at and left

- `process_replace` and the end of a process against faults of the other
  threads (4.4): right, by `endOthers` and `leaving`, `settle`,
  `awaitLeft`.
- The loaded set as the claim's list of processors: a marked processor
  is in the set since before its mark, and one that enters after the
  claim's read marks after it.
- `Thread.notice` read without G, as `words.call` reads it: a thread
  told something after the read is brought in by the interrupt sent to
  its processor, which it takes at the fault's return.
- The way out's passes left out, as for a call on a word: the tick, the
  events and the end of a slice come by interrupts.
- The audit's first look could say what is not so (4.12, changed: a
  count instead of two reads); the check for a forgotten claim cannot be
  made as it was written, `Space` has no set (4.12, changed).

## 10. As built

Built on 2026-12-30 in the order of section 7: F0 (`bytes.mlx`), F1
(`memory.mlx`: `Stock`, `Frames`), F2 (`memory.mlx`: `claim`, `markFor`;
`Process.claim`), F3 (`faults.mlx`, `Space.makeUnlocked`, `trap.mlx`,
`counters.mlx`, `native/system.mlx`). F5 is not built: 10.3 says why.
Sections 2 to 8 stand as the design; where the code differs, this
section says how and why, and it is the code that holds. 10.7 is the
last reading before the trunk: what it measured, and the two things it
changed (a change that waits no longer turns a fault away, 10.1's 7;
the claim's look at the loaded set).

### 10.1 Where the design was changed

1. **"Out" needs one count a stock, not three conditions** (rule 16,
   4.5). The design asked for no batch moved, no stock's count of takes
   and gives moved, and no processor with frames in its hand. Built: a
   stock has one word, `hands`, which a processor adds to by a locked
   instruction before it takes the first frame of a hand and again
   after the last went into a table or back: odd while it has a hand.
   `Frames.elsewhere`, under G, says "out" only after a look at the list
   and every stock in which no `hands` was odd and their sum was the
   same before and after. A frame is in a stock, in the list or in a
   hand; the first two are looked at under their locks, and the third
   is what the word says. The count of takes and gives under S was the
   same fact written a second time.
2. **`Stock.fresh`**. `freeFrames()` meant "frames that came back" for
   722 (a reclaimed page of the boot archive is one of them, a frame of
   the spans' rest is not). A stock that fills from the spans counts
   those apart, so the figure keeps its meaning.
3. **`freeFrames()`, `walkFree()`, `empty()` in place of the fields**
   `freeList` and `freeCount`, which no longer exist. Tests that read
   the fields (722, 740, 931, `tests/support`) call these; none asks
   less than before.
4. **The stock is chosen by who holds G** (`memory.withKernel`, set in
   `smp.take`): the functions under G have no processor's number at
   hand, and to ask the processor for it costs a call a frame.
5. **The hold is set before the compare-exchange and taken back by the
   loser** (rules 9, 10). The design set the count "while the frame is
   in its hand"; built, it is set to 1 right before the exchange, so
   that whoever reads the entry the moment it is there finds a held
   frame, and the loser sets it back to 0 before the frame returns to
   its hand's rest.
6. **A fault that meets a claim goes with the lock at once.** Tried and
   measured: to wait at the claim for its end, answering flushes, and
   mark again. In the bench the faults with G went from about 21,000 to
   12,000 to 15,000 and `touch` with four threads did not rise (two
   runs each, in turns); the fault waits for the same hold either way.
   Taken out again.
7. **The reaper needs no claim**, as section 9, 3 has it; built so.
   Tables are never freed while a space lives (`Space.destroy` alone),
   which is what lets a walk without G follow them. **`changeCount` as
   the second line was built and is taken out again** (10.7): a fault
   without G no longer reads it. Section 2's second condition, 4.2's
   first step under the mark and rule 8 are not in the code; rule 7 is
   what holds, alone.
8. **The claim is where a function writes, not only at the top of a
   call**: `Process.claim()` is the first statement of every function
   of `process.mlx` that writes a space (`releaseMemory`,
   `breakForThread`, `ownForKernel`, `addRegion`, `giveBack`,
   `removeRange`, `fault`, `place`, `dropPages`, `mmapAt`, `mapFixed`,
   `reserveAt`, `placeNext`, `unreserve`, `makePage`,
   `spreadObjectPage`, `mapShared`, `munmap`, `unmapNow`, `brk`, `load`,
   `mapPage`, and the parent's in `forkFrom`); `prepare` and
   `prepareRead` claim only where a page is absent or to be owned, and
   read the entry again (rule 6). A second claim in one hold is a load
   and a compare.
9. **The audit**: `Broken.MARK` (18: a mark outside a fault, or one that
   names a space the processor has not loaded) and `Broken.STOCK` (19: a
   stock with more frames than its bounds). The check of 4.12 for the
   tests' kernel is `memory.claimsChecked`: `Space.written()` in `map`,
   `drop`, `dropRange`, `breakAt` and `clone` counts a writer that found
   no claim while another processor has the space loaded; 931 and 939
   run with it and fail when the count is not 0.
10. **The counters are five words, not four**: those that made pages,
    those that found the page there, those that began so and went with
    the lock, the cycles of the first two, and of the third kind those
    that met a claim (`system_info` words 318 to 322; the spec's call
    52; `sysinfo`'s line "page faults without the kernel's lock"). The
    last was added when the first bench asked what the faults with G
    were, with a sixth for those that met a change that waits; that one
    went with the look it counted (10.7). `pageFaults` (word 4) is
    every fault served, as designed.
11. **The tests' cases** differ from the list of section 7 in three
    places. `touch-end` ends the process from one of its own threads
    (`process_exit`) while the others touch, not from outside.
    `touch-drop` is part of `touch-unmap`: the same threads touch while
    the caller drops runs of their pages in place, maps and unmaps
    beside them, so that changes wait.
    Memory that runs out is tested on the host (931, every third round;
    939's last part), not in `threadtest`: a program that takes all of a
    machine's memory in a check that runs beside others ends them.

### 10.2 The tests

- `tests/937_kernel_frame_stocks_runtime.mlx` (F1): every frame handed
  out once, a stock's bounds, a batch out and in, taken elsewhere, "out"
  when all are gone and not while a hand has frames, free memory the
  same after any sequence, a cleared frame is zero, `reclaim`.
- `tests/938_kernel_space_claims_runtime.mlx` (F2): a mark makes a claim
  wait, a claim turns a mark away, two spaces, the claim's end with the
  hold. With `awaitMark` taken out it fails (check 41).
- `tests/939_kernel_quiet_faults_runtime.mlx` (F3): the steps of
  `makeUnlocked` one by one; four processors on the same pages while a
  fifth claims the space and drops them, 3,000 rounds (22,505 pages made
  in one run, each by one processor; turned away by the claim 83,582
  times); memory out; every frame back. It fails with the claim's read
  in `markFor` made blind, and with the compare-exchange replaced by a
  store (check 41: a page written under a claim, or made twice).
- `tests/940_kernel_fault_schedules_runtime.mlx` (the review, 10.6):
  a fault that stands at its mark while the holder makes a call on the
  same memory and goes on in the claim's wait, one schedule a call:
  `prepare` for a write and for a read, `prepareRead`, a fault with the
  lock, `memory_unmap`, the break lowered, a branch, a third space
  claimed in one hold; and a second entry of the kernel inside a hold,
  which does not end the hold's claim.
- `tests/931_kernel_memory_threads_runtime.mlx` runs with
  `claimsChecked`, compares its audit's counts where no processor has a
  hand (10.6) and ends with both kinds of fault (8,387 without the
  lock, 24,039 with it in one run).
- `threadtest`'s case `touch`, ten lines
  (`tools/check_brix_threads.sh` counts 128 up to 8 processors, 124
  above), at 1, 4 and 16 processors.

### 10.3 What was measured

All of it under QEMU (TCG, four processors on a host of four that other
jobs used at the same time: its load was 2.4 to 4.8 during these runs).
Nothing here is a real machine's figure, and the four-processor figures
are bounded by the host as well as by the kernel; the two were not
separated.

**Instructions, one processor** (`tools/check_brix_costs.sh`'s run under
`-icount`, the least of 64 samples; the trunk's kernel, then each step):

| call | trunk | F0 | F1 | F2 | built |
|---|---|---|---|---|---|
| first write to a fresh page (one-page map) | 6,384 | 2,787 | 2,878 | 3,083 | 3,503 |
| first write to a fresh 16-page map | 76,747 | 19,195 | 18,719 | 18,984 | 13,383 |
| copy-on-write break | 10,399 | 6,802 | 6,776 | 7,011 | 6,404 |
| map of one page | 2,106 | 2,106 | 2,110 | 2,311 | 2,297 |
| unmap | 3,056 | 3,056 | 2,968 | 3,233 | 3,219 |
| fixed map among 150 regions | 2,951 | 2,951 | 2,955 | 3,215 | 3,201 |
| umask (any call) | 2,052 | 2,052 | 2,056 | 2,063 | 2,070 |
| spawn | 115,344 | 78,553 | 78,257 | 78,557 | 78,593 |
| branch | 325,706 | 282,542 | 282,132 | 283,207 | 280,747 |

A fault with one processor is 3,503 instructions (the aim: not above
9,170). Nearly all of the gain is F0's, and F0's gain is `-icount`'s
and QEMU's: a page cleared by `rep stosq` is one instruction there for
4,096. F3 by itself made the one-page fault dearer by 420 instructions
(a hand of 19 frames is taken and 18 given back) and the 16-page one
cheaper by 5,600 (one fault for the sixteen).

**The bench** (`touch`: threads that map 32 MiB each, write every page
once and unmap; pages a second; three runs each of the trunk's kernel
and this one in turns, two samples a run, the median of the six and
their range):

| | trunk | built |
|---|---|---|
| one thread | 82,692 (74,955 to 85,807) | 348,881 (301,801 to 388,755) |
| four threads | 65,531 (35,373 to 70,646) | 471,217 (181,606 to 777,456) |
| one process | 64,104 (47,216 to 81,613) | 324,826 (240,058 to 409,600) |
| four processes | 41,429 (20,020 to 71,820) | 557,740 (505,094 to 777,875) |
| map+touch+unmap of 64 pages, one thread | 68,155 | 265,836 |
| the same, four threads | 43,303 | 162,197 |

(The processes' figures are a program of the bench's kind made for this:
each process maps, touches and unmaps eight times, and the time is taken
until all have ended.)

- Four threads make more pages a second than one, which they did not:
  1.35 times by the medians, 1.8 and 2.1 times in the first run, when
  the host's load was lowest. **The aim of 2.5 times is not reached**, for threads
  or for processes (1.7 times).
- One thread is 4.2 times the trunk's. That is F0 and the fault around
  (sixteen pages a fault), and it is QEMU's gain for the larger part: a
  real machine clears a page in time that QEMU does not count.
- The kernel's lock for faults: held 11.4 x 10^9 cycles in 25,000 holds
  by the trunk in the threads' run, 2.6 x 10^9 in 14,000 by this kernel;
  in the processes' run 18.9 to 42.4 x 10^9 cycles in 41,143 holds
  against 0.015 x 10^9 in 143. The waits for the kernel: 8,826 ms
  against 3,922 ms (threads), 35,962 ms against 150 ms (processes).
- What still takes the lock with four threads: of 79,000 to 167,000
  faults a run, 4,800 to 16,700 (6 to 10 percent). The counters say
  which: they met a claim (another thread of the process was in
  `memory_map` or `memory_unmap`) or a change that waits (an unmap
  whose pages another processor had not let go yet); in two runs two
  thirds were claims, in the third nearly all were waiting changes.
  None was a copy-on-write break. With four processes 4 faults of
  41,088 took the lock. (The waiting changes turn no fault away any
  more: 10.7.)
- `pair`, `wake` and `clock` do not touch a fault. `pair` with two
  threads: 19,284 against 19,368. `wake` and `clock` with one thread
  came out lower in these runs (179,246 against 228,092 and 179,483
  against 244,849 a second, medians of three); this kernel's runs came
  second in every turn and the host's load rose through them, a call's
  instructions are 0.9 percent more (the table above), and the path of
  `clock_read` has one compare more (`trap.mlx`). The difference is
  taken for the host's, and that is not shown.

**F5 is not built.** Its condition was that F3's figures still show
faults with G that it would take away. They show faults with G, and the
counters say they are claims and waiting changes, which F5 does not
touch; copy-on-write breaks are none of them in the bench.

**`tools/check_brix_passes.sh`** (once, without `--record`):
five runs at each count, medians. Of the five bounds the trunk fails
(-smp 1: a call 3,850, a fault 9,170, an interrupt 13,705; -smp 4: a
fault 10,326, `tick_takes` 2), two still fail: a call at -smp 1 is
3,800 (bound 3,631) and an interrupt 13,716 (bound 10,277; 11 more than
the trunk's). The others hold: a fault is 3,747 at -smp 1 and 4,890 at
-smp 4, and `tick_takes` 0 (0 to 1). A call at -smp 4 is 4,970. The
fault's figure is not what it was, as the next paragraph says: it is
the mean hold of the faults that took the lock.

What it should count from here on: `fault_cycles` is the cycles G was
held for faults by the number of such holds. The holds are now the
faults that could not be made without G, which is another population
than the record's. The figure that says what a fault costs is
(the cycles G was held for faults + word 321) by (the holds for faults
+ words 318 and 319). The script and its record are the owner's; the
words are there.

### 10.4 What is worse, measured

- A call that changes a space costs 163 to 250 instructions more with
  one processor (map 2,106 to 2,297, unmap 3,056 to 3,219, a fixed map
  2,951 to 3,201): the claim, made at each function that writes. Every
  call costs 18 more (the claim's end at the unlock, the stock's
  owner). `tools/check_brix_costs.sh` holds, 18 instructions below its
  bound at the nearest of its 78 figures (a fixed map among 30,000
  regions); it failed there by 3 before the claim's look at the marks
  was shortened. (10.7 takes 46 of them back: 117 to 204 more than the
  trunk, and 64 below that bound.)
- A first write to a mapping of one page costs 420 instructions more
  than without F3, for the hand.
- A threaded program whose other threads map and unmap all the time had
  up to a tenth of its first touches behind G still, as 10.3 says; one
  to three in a thousand since 10.7.
- Up to 88 frames a processor rest in its stock; a hand holds up to 19
  for the length of a fault, and free memory as told is short by them.
- `tools/check_brix_unpack.sh`: two branches of a program now end at
  the same moment and wrote their lines into each other on the one
  terminal; `chunkprobe` writes the line by one write. The check is
  what it was.

### 10.5 Open

- Why four processors stay below 2.5 times one. The kernel's lock is
  not it for processes (150 ms of waits in a run). Not looked at: the
  list's lock (a stock takes a batch every second fault, and an unmap
  gives its frames back in batches), the line of the space's counts (section 8),
  and the host, which had fewer than four processors free.
- Everything on a real machine: the two forms of clearing, the sizes of
  the stocks and the hand, the cost of the claim's locked instruction.
- A hand sized by what the fault will make (one frame for a one-page
  mapping) would take back the 420 instructions; the region is read
  under the mark and the hand is taken before it, so it needs the hand
  given back in part or the region's size guessed.
- The claim's cost: measured in 10.7. It was not the calls of `claim`
  in nested functions, as this section said first, but the claim's
  loop over the loaded set's four words (115 instructions); 69 are
  left of it, 28 of the rest of `claim`, and some 34 of the checks at
  the unlock and where a space is written.
- `check_brix_passes.sh`'s figure for a fault, as above.

### 10.6 The review of the races

A second reader went through every word two processors share (the
marks and the claim, the entries, the counts, the stocks, the list, the
hands, the regions and the break's bounds, `changeCount`, the loaded
sets) and through the schedules of section 9 once more, without leaning
on this document. It found no race in the kernel and no frame in two
hands or in none. What it found is in the tests.

**931 failed by chance since F3.** Its audit holds the kernel's lock
and compared each space's count with a walk over its tables, and the
free frames walked with the free frames counted. A fault without the
lock runs beside the audit: it writes a page and then the count, and
its stock takes a batch off the list between the audit's walk of the
list and its walk of the stocks (32 frames walked twice), or its hand
is out at one look and back at the other. At the branch's head 5 of 14
runs ended with check 60 on a loaded host; walked and counted again in
the same hold the numbers agreed each time, so the kernel's count was
right and the check was not. Now the audit compares where the sum of
the hands' counts (`Frames.handsStill`) was the same before and after
with no processor's hand out, looks again up to 200 times, and says how
many comparisons it left out (0 to 12 of 47,000 to 135,000 in 13 runs,
all passed). With more than a tenth left out, or none made, it fails.

**Rules that no test noticed.** Each rule below was taken out of a copy
of the kernel, one at a time, and the host tests run against the copy
(931 as it is now; some of its earlier "noticed" were the failure
above):

| the rule taken out | noticed by |
|---|---|
| a hand's frames are cleared | 937, 939, 931 |
| `Process.fault` claims | 931 (a count or a forgotten claim, checks 52 and 82); 940 (the call did not wait) |
| `forkFrom` claims the parent | 931 (a forgotten claim, check 82); 940 (the branch did not wait) |
| the region's kind is asked before a fault makes a page | 931 |
| a frame is held before the entry's compare-exchange | 939, 931 |
| the counts are added atomically | by chance: 939 in 5 runs of 6, 931 in 1 of 6 |
| the claim's word is written by a locked exchange | 939 (not 938, not 931) |
| the mark is written by a locked exchange | 938, 939 |
| "out" only after a stable look at the hands | 937 (not 939, 931) |
| the hands' count is kept | 937, by standing still (not 939) |
| `prepare` and `prepareRead` claim and read the entry again | **none before**; 940 (checks 14, 24) |
| a claim at "every space" waits for the marks | **none before**; 940 (check 94) |
| the claim ends with the hold's last entry, not with one inside it | **none before**; 940 (check 112) |
| the claim waits for a mark at all | 938; 940 (check 54) |
| `mmapAt` claims | **none before**; 940 (check 101) |
| `brk` claims | **none before**; 931 (check 82), 940 (check 101) |
| a fault goes to the lock while `changeCount` is not zero | none, and none is owed: the reaper's own rule (it writes only held and present entries, 9.3) is enough, and this one is the second line. (Taken out of the kernel for good in 10.7.) |
| `memory_unmap` claims | none, and none is owed: `removeRange`, which it calls, claims before anything is written |
| a frame is held by nobody again when the compare-exchange lost | none, and none is owed: the frame stays in the hand, and whoever takes it next writes its count |

The five in bold are why `tests/940_kernel_fault_schedules_runtime.mlx`
was written and why `Process.mmapAt` and `Process.brk` ask
`Space.written()` where they write a region and the break's end
themselves (a load and a branch each while `claimsChecked` is off, and
only the tests' kernel turns it on). Without `prepare`'s second read
the kernel maps a page over the one a thread has just made and
written: the thread's write is gone and its frame is in no table. 931
passed with the rule out: its threads meet that window too rarely.

940 makes each schedule on one thread of the host: processor 1 takes
its hand and sets its mark, processor 0 takes the kernel and makes the
call, and the pause in the claim's wait is where processor 1 makes its
pages and writes them. It cannot put one processor between another's
load and store; that stays with the tests that run threads (938, 939,
931).

Not shown by any test, and said here instead:

- Everything about real processors that the host's threads and QEMU's
  do not show: the order of a store and a load in two processors (the
  mark's and the claim's exchanges are locked instructions, which the
  tests see only as "not a plain store"), a non-maskable interrupt in
  the middle of a fault (one that meets the kernel is only taken note
  of, `trap.mlx`; read, not tested).

Seen and left, because they cost speed and not safety:

- `Process.load` for a new process claims a second space in the
  spawner's hold. From then to the end of that hold the claim says
  every space, and every fault of every process goes to the lock.
- A fault takes its hand of nineteen frames, and clears those the
  stock had not cleared, before it asks whether the space is claimed
  and whether the page is anonymous memory at all; one that is turned
  away has done that for nothing.

The runs of the review (QEMU on a host of four processors with a load
of 10 to 25, so nothing here is a time): `check_brix_threads.sh` with 4
processors three times and with 16 twice. Four passed, with 14,798 to
18,968 faults without the lock in `touch` and no line of the audit's
in a serial log. The first run with 4 ended at the script's bound of
900 s for `threadtest` with every case up to the last ones passed and
none failed: the host, not the kernel. `check_brix_smp_many.sh` for 8
and 16 failed in 5 of 8 starts at its first case, waits of 15 ms that
must end within 20 ms, which has nothing of a fault in it and passes on
a quieter host; it passed for 8 and for 16. 64 processors were not run.

### 10.7 The last reading before the trunk

A third reader took the branch as a whole on 2026-12-30: measured again,
ran the system's own checks, and read the code for what could be
simpler. Two things changed in the kernel, one word left `system_info`.

**A change that waits turns no fault away any more.** A fault without G
read `changeCount` and went to the lock while it was not zero (rule 8,
the second line behind rule 7). With four threads that map, touch and
unmap, an unmap of one nearly always waits for the other processors, so
that look sent the first touches of all of them to the lock: 2,864 of
the 2,947 faults that took the lock in one run of the bench and 3,044
of 3,158 in the next, of 40,000 to 50,000 faults (10.3 saw them as a
third to nearly all). The look is gone. What it said, the entry says:
an unmap in a space that other processors use holds every entry it
drops until all of them answered, a held entry is not zero, and a fault
without G writes an entry only by compare-exchange from all zero; who
lets a complete change go writes held entries and ones that are there
(rule 7; `reap.mlx` shows that this alone keeps the held frame). An
entry that is zero has no translation left in any processor. The fault
with G asks no more either: `Process.changeAt` looks at the entry (held:
wait; there and not writable: a break or a narrowing), not at the
change's range, and makes a page at a zero entry beside a waiting
change as it always did. And no region or break covers a place whose
change waits unless the pages were dropped in place: a map at a fixed
place and the break raised wait for the change first, a place given
back is passed by or its change completed (`mapFixed`, `brk`,
`fromFreed`, `completeOver`). Tests: 939 has the held entry that is
never written and the run that ends at one; 931 runs faults without G
beside changes that wait (5,986 of them in one run, 9,969 faults
without the lock) and audits every count and frame. The counter of
faults that met a waiting change (word 323) went with the look: the
counters are 50 words, `system_info`'s words end at 323, `sysinfo`'s
line says the claims alone. `faults.on`, a switch nothing wrote, is
gone too.

**The claim reads the loaded set's words one by one.** 10.5 took the
claim's cost for the calls of `claim` in nested functions. Measured (a
copy of the kernel with the claim cut short at two places, under
`-icount`): the loop over the set's four words, which finds that the
process runs on this processor alone, was 115 of a map's 195
instructions over the trunk; the rest of `claim` 28. The words are now
read once, written out, this processor's bit taken out, and nothing
left is the end; the walk over the marks, for a space other processors
use, reads what was read. 69 instructions for the 115. 938 (check 41)
and 940 (check 54) fail where the short way returns with another
processor in the set.

**Instructions, one processor** (`tools/check_brix_costs.sh`, the least
of 64; it passes, no bound touched):

| call | trunk | as handed over | now |
|---|---|---|---|
| first write to a fresh page (one-page map) | 6,384 | 3,503 | 3,488 |
| first write to a fresh 16-page map | 76,747 | 13,383 | 13,368 |
| copy-on-write break | 10,399 | 6,404 | 6,356 |
| map of one page | 2,106 | 2,301 | 2,255 |
| unmap | 3,056 | 3,219 | 3,173 |
| fixed map among 150 regions | 2,951 | 3,201 | 3,155 |
| fixed map among 30,000 (bound 3,485) | 3,217 | 3,467 | 3,421 |
| umask (any call) | 2,052 | 2,070 | 2,070 |
| spawn | 115,344 | 78,593 | 78,547 |
| branch | 325,706 | 280,747 | 280,605 |

(10.3's 2,297 for a map was before the review's check in `mmapAt`,
which costs a load and a branch while it is off: 4.)

**The bench again**, on a worse host than 10.3's: its load was 9 to 17
on four processors for all of it, so every figure is a third to a half
of 10.3's, and what the host gives four processors at once is itself
the question. Runs in turns with the trunk's kernel (`k-now`); pages a
second, medians with their ranges:

| four processors | trunk | as handed over | now |
|---|---|---|---|
| `touch`, one thread | 26,171 (7,442 to 54,742; 14 samples) | 161,597 (100,755 to 220,537; 4) | 160,528 (103,286 to 257,004; 16) |
| `touch`, four threads | 11,598 (5,898 to 18,209) | 108,266 (88,977 to 120,091) | 144,974 (71,034 to 225,933) |
| four threads by one | 0.44 | 0.67 | 0.90 |
| one process | 23,587 (12,931 to 53,806) | 134,035 (106,910 to 144,352) | 160,422 (102,400 to 249,186; 8) |
| four processes | 11,285 (5,957 to 21,629) | 161,705 (150,311 to 173,835) | 182,724 (85,639 to 289,982) |
| map+touch+unmap of 64 pages, one thread | 25,040 | 147,930 | 82,276 |
| the same, four threads | 7,551 | 20,953 | 19,942 |
| G held for faults, a run with threads | 3,469 to 12,637 holds, 11.3 to 13.8 x 10^9 cycles | 3,033 to 3,244 holds, 2.5 to 3.0 x 10^9 | 115 to 201 holds, 0.09 to 0.52 x 10^9 |
| faults that went to the lock, of those begun without | | 2,947 to 3,158 of 40,000 to 50,000 | 29 to 115 of 30,000 to 68,000, all but 5 each for a claim |
| waits for the kernel, a run with threads | 8,554 ms | 4,155 ms | 2,570 ms |
| the same, four processes | 122,178 ms | 945 ms | 837 ms |

With one processor (`-smp 1`) `touch` is 44,427 for the trunk (29,055
to 86,254; 12 samples) and 184,950 now (71,862 to 270,700; 8).

What this says, and what it does not:

- **10.3's 1.35 times is not what this host shows.** Four threads made
  0.67 of one thread's pages as handed over and make 0.90 now; four
  processes 1.2 and 1.1 of one. Four threads make twelve times the
  trunk's four, and still not more than one thread here.
- **The host is most of that, and how much is not shown.** `wake`
  takes no lock and shares nothing: on the quiet host of the baselines
  four threads made 3.5 times one thread's calls (842,000 for 240,000).
  In these runs they made 1.1 times with the trunk's kernel (111,654
  for 102,341; 22 samples each) and 1.2 with this one (121,209 for
  97,977; 25). So four processors got little more from this host than
  one, whatever they did, and 0.90 is to be read against 1.1 to 1.2,
  not against 4. A quiet host or a real machine is where the aim of 2.5
  can be asked again; nothing here answers it.
- **G is not what holds a first touch any more**: 157 holds for a
  fault in a run with threads (median) against 8,302 for the trunk.
  Some 70 of them are first touches that met a claim; the others are
  faults that never were a first touch (91 in the run with one
  processor).
- **A fault takes two to three times the cycles when four processors
  make them**: 147,000 a fault without the lock with one processor
  (97,000 to 209,000), 307,000 with four threads (206,000 to 453,000),
  429,000 with four processes (263,000 to 697,000). Four processes
  share neither a space nor its counts, only the frames' list, so the
  space's count line is not it; the list's lock or the host, and those
  two are not separated.
- **map+touch+unmap with four threads is a quarter of one thread's**,
  as it was a third for the trunk: every unmap of a thread waits for
  the other three processors' answers, and a processor of QEMU that
  the host has taken away answers a time slice later. The faults are
  not what is slow there.
- **`pair`, `wake`, `clock` are the trunk's.** 10.3 had `wake` and
  `clock` with one thread lower than the trunk's and took it for the
  host's without showing it. With 22 and 25 samples (a bench of those
  alone, in turns): `wake` with one thread 97,977 against the trunk's
  102,341, `clock` 112,805 against 110,300, `pair` of two 9,031
  against 7,219: no difference to be seen in ranges of one to four.

**The system as a whole** (the final kernel; QEMU under the same load):

- `check_brix_costs.sh`, `check_brix_regions.sh`, `check_brix_session.sh`
  (the session's end, from the desktop down to the kernel),
  `check_brix_crash.sh` (16 lines: a
  program's mistake ends in the same report and event) and
  `check_brix_libc.sh` (30 lines) pass. The last two need mlx-cc's
  headers, which this worktree's `mlx-out` does not have; they ran
  with the main checkout's `mlx-cc` (`MLX_CC`), the kernel and the
  library built from this tree.
- `check_brix.sh` stops at its eleventh step, as on the trunk: the
  image has no `/system/programs/printf`. A scratch copy with that line
  and the list of `/devices` (it has `sound` now) set right passes all
  38 steps; the native tool's lines are the expected ones, with
  "system info words, with the counters 323" and "memory, free and
  processors make sense".
- `check_brix_unpack.sh` stops at "brix-image, whose table of chunks
  is none, was started", as with the trunk's kernel (10.4); every step
  before it passes, memory out in the middle of a read among them.
- `check_brix_handles.sh` fails two cases with one processor (the
  process that uses memory up ends by a page fault on its stack, and
  a replaced program's handles). **Both fail the same way with the
  trunk's kernel** and the same tool (`k-now`, run for this), so they
  are the trunk's, not this change's; they are not looked into here.
- The code graph's part of `check_brix_passes.sh` (the passes' reads
  of the briefs and the tables) passes; its timed part was not run
  again.

**Left as it is.** The hand of nineteen frames taken before the mark
(420 instructions of a one-page first touch, and of a fault that is
turned away): to size it the region must be read, and that is under
the mark, where no lock may be taken. `Process.load` claiming a second
space in the spawner's hold. The `claimsChecked` look in `mmapAt` and
`brk` (four instructions a map).

### 10.8 Frames in one piece, once memory was used up

`allocateContiguous` handed out memory that no one had ever used, and
nothing else. On a machine whose memory had been used up once it found
none ever after, though nearly all of it was free again: a socket needs
16 KiB in one piece and a connection as much again, so no connection was
made until the next start, but for as many as had been open at one time
before (rings.mlx keeps those). `tools/check_brix_handles.sh` met it when
its case `memory` ran to its end again: the case `refused` after it could
not connect to its own machine.

It now looks in the list when no span has a piece that long
(`Frames.runBack`): every frame of the list is marked in its count of
holders, the counts are read from the lowest frame up for the first run
that is long enough, and the frames of the run leave their batches
(`takeOffList`). What lies in the stocks is not looked at. The walk costs
what the memory is large, some milliseconds a GiB, with the list's lock
and the kernel's held; it is made only when the untouched memory has no
piece, and rings.mlx keeps what it got. A frame can be held by 65,534
now, one fewer, since 65,535 is the mark.

Tested by 937 (runs of four out of 300 frames given back by chance until
there is none, each step walked and counted; every second frame held:
none of two) and by the two cases of the handles tool, one after the
other and twice, at 512 MiB in QEMU.

## Checked for this document

Read: `memory.mlx`, `process.mlx` (the changes, `fault`, `prepare`,
`prepareRead`, `makePage`, `imagePage`, `filePage`, `sharedPage`,
`spreadObjectPage`, `load`), `trap.mlx` (`brix_trap`, `handle`,
`wayOut`), `words.mlx`'s head and `reach`, `spin.mlx`, `flushes.mlx`,
`regions.mlx`'s head, `scheduler.mlx` (`terminate`, `settle`,
`leaveEnded`, the audit), `smp.mlx` (`take`, `letGo`, `noteFlush`,
`completeFlush`), `bytes.mlx`, `counters.mlx`. Measured: section 1, by
the probes and the two checks named there; the bench in turns. Run: the
four models. Not run: any of the kernel's tests (no kernel code is
changed).

For section 9: read besides `process.mlx` whole where it writes a space
(the changes, `forkFrom`, `removeRange`, `mmapAt`, `mapFixed`, `brk`,
`munmap`, `spreadObjectPage`, `mapShared`, `load`), `memory.mlx` whole,
`regions.mlx`'s head and its writers by `mlx-codemap`, `words.mlx`'s
head and `reach`, `spin.mlx`, `flushes.mlx`, `smp.mlx` (`take`, `letGo`,
`stopAllBut`, `holdOthers`, `holdHere`, `noteFlush`, `completeFlush`,
`waitFlush`), `trap.mlx` (`stop`, `brix_trap`, `finishWord`, `wayOut`,
`held`, the fault in `handle`), `scheduler.mlx` (`endOne`, `leaveEnded`,
`settle`, `freeAllButRunning`, `reapChanges`), `gpucalls.mlx`'s `pin`
and `mapMemory`. Run: the five models (`run.sh` exits 0), and the bench
twice with `touch` alone (section 9, 10). Not run: any kernel test.

For section 10: built and run as its 10.2 and 10.3 say. Run besides,
with the built kernel: the kernel's host tests 722, 723, 925, 926, 930
to 939 (22 programs), `tools/check_brix_waits.sh`, `check_brix_smp.sh`,
`check_brix_threads.sh` at 1, 4 and 16 processors,
`check_brix_regions.sh`, `check_brix_costs.sh`. `check_brix_unpack.sh`
and `check_brix.sh` stop at steps that stop with the trunk's kernel
too (a program whose table of chunks is none is started; the image has
no `/system/programs/printf`, and `/devices` lists `sound`); a copy of
`check_brix.sh` with those two lines changed runs to its end.
