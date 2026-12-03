p='SMART-THREADS.md'
t=open(p).read()
bad=0
def R(a,b,count=1):
    global t,bad
    n=t.count(a)
    if n!=count:
        print('MISMATCH',n,'x:',a[:70].replace('\n','/')); bad+=1; return
    t=t.replace(a,b)
# 3.6 rows
R('| 7 | `std.thread.Turns` | arrives in **S1** as a plain struct','| 7 | `std.thread.Turns` | arrives in **S1b** (step 8) as a plain struct')
R('`std.turns.begin` answers a `Turns` that releases nothing when its caller\'s frame is not on the arena it located | from S1 a thread','`std.turns.begin` (S1a, step 6) answers a `Turns` that releases nothing when its caller\'s frame is not on the arena it located | from S1b a thread')
R('| 8 | Std\'s part of L6 (H6) | named **S2b**, lands with L6: serial tasks, Safe Threads (node, cancel word, check points, the parking-lot join, `stopMs`, the error rule). **L6 needs S2** (and through it K3) |','| 8 | Std\'s part of L6 (H6) | serial tasks land with **L6a** (step 21); Safe Threads (node, cancel word, check points, the parking-lot join, `stopMs`, the error rule) are **S2b**, with **L6b** (step 22), which needs S2 (and through it K3) |')
R('Everything else stands as SMART-INTERFACE.md states it.','''| 16 | `std.mem` is taken: it is `std/bootstrap/mem.mlx`, a closure module with 4,424 uses in the tree | the shared allocator's module is **`std/src/shared.mlx`, `std.shared`**: the sealed `SharedAllocator`, `AllocError`, and the process heap as **`std.shared.heap`**. Where the designs write `std.mem.shared`, read `std.shared.heap`. `std.mem` is not touched | a module that re-exports `std.mem`'s functions and adds the type changes the code of every caller (probe `plan5/alias`: 467 against 435 bytes) | IF 5.3, LANG 3, RT 3.5 |
| 17 | The owner's line beyond tiles by value | two primitives in step 21, `parallel_chunks` and `parallel_map` (3.4), as T1 rows. **Unreviewed**: they are on G2's list | a flat buffer would go one element a call, and a filter that reads neighbours had no safe form (IF 5.1 gives every body one `*T`) | IF 4 (T1), IF 5.1 |
| 18 | `host.brixos.mlx`'s descriptor tables (RT 5.2: "under a lock word of the module's own") | **no lock**: a `u32` a descriptor, read and written whole; a stale entry is caught by the handle's generation, as today | `handleFor` is on every read, write and close of every brixOS program; a lock pass there is outside decision 5.1's budget | RT 5.2, RT 8.1 |
| 19 | A program whose threads all wait for each other (H7) | a thread in a word wait counts as able to go on alone in `wakesAlone`, as `pause` does today: the system idles, and Ctrl-C or kill ends the program | counted as waiting for another, one deadlocked program under a waiting shell would make the kernel restart the first process and free all others (`switchTo`, `trap.end`) | RT 1.3 |
| 20 | Errors a parent can handle | step 20 makes `return Set.Member` compile in a function or block typed `!T`, and `match` on an open error union against set members. IF 5.1's sentence "Mlx cannot inspect an error union without propagating it" is true of the open union only, and only until then; V5 is narrowed (2.5) | probes `owner4/`: `open3`, `open4`, `open6` refused today; `catch4`, `catch6` (typed unions) exit 13 | IF 0, IF 5.1, LANG V5 |
| 21 | Step names | **K0b**, **M0** new; S1 is **S1a** and **S1b**; L6 is **L6a** and **L6b** (+ S2b); K4 is **K4a** (calls 94, 95, 97 without classes) and **K4b**; K5 is **K5a** (frames by domain) and **K5b**; L12's first item is **L12a** (step 27); K2b moves before S4, and **the user clock is S4's**, in `std/src/thread/clock.mlx` (`std.time` is a closure module and takes no `@cycles`); the `unsafe` around the closure's 69 globals moves from S1 to L6b and L7 | 4.7 | IF 10, RT 7.1, LANG 8 |
| 22 | The thread table's reserve | "128 slots kept for user 0" is dropped; in its place: a process takes at most half the table, and as many slots as the process table has entries are kept for first threads | decision 5.2 | IF 8, RT 1.1 |
| 23 | The three checks | (I) has the modes (Ic) and (Is) and a list without WebKit's C++; (P) is by pass kind and by cause, at `-smp 1` and `4`, against committed numbers; (S) counts on brixOS under `-icount` and on the host for the small workload only (4.0) | each was defined in a way that could not see what it was used for | IF 9.9, RT 7.2, RT 8.1 |
| 24 | K2c | brings the ready queue (one FIFO); K4b splits it by class | with every slot parked, a `scan` over the briefs still visited them all at each switch | RT 1.6 |

Everything else stands as SMART-INTERFACE.md states it.''')
# 4.6 table step names
R('| the five sentences of step 11 | L0 |','| the four sentences of step 14 | L0 |')
R('| K1 | a by-value aggregate parameter is the caller\'s storage, captured by reference | copied into the context | L6 |','| K1 | a by-value aggregate parameter is the caller\'s storage, captured by reference | copied into the context | L6a |')
R('| `const` only | L6 |','| `const` only | L6a |')
R('| thread entries; sealed | L6, L3 |','| thread entries; sealed | L6a, L3 |')
R('| V15; counts corrected; `Turns` in S1 | —, L1, S1 |','| V15; counts corrected; `Turns` in S1b | —, L1, S1b |')
R('| the joiner gives the pair back | S1, X0 |','| the joiner gives the pair back | S1b, X0 |')
R('| the wait links into the scope\'s list | L6/S2b, S3 |','| the wait links into the scope\'s list | L6b/S2b, S3 |')
R('| S2b; `Turns` in S1 | L6, S1 |','| S2b; `Turns` in S1b | L6b, S1b |')
R('| each one sentence: steps 5, 9, 3.6 #14, decision 5.6, step 5 | S1, K2c, K2 |','| each one sentence: step 6, step 12, 3.6 #14, 3.6 #19, step 8 | S1a, K2c, K2, S1b |')
R('| section 6; step 23; K2a | O1, K2a |','| section 6; the profiler in step 8; K2a | S1b, K2a |')
# section 6.1
R('| **The twenty fixes of 4.6 are unreviewed.** Each was proposed by a critic and none attacked since |','| **The twenty fixes of 4.6 are unreviewed**, and so are the two primitives of 3.6 #17 and the rule of step 27. Each fix was proposed by a critic and none attacked since |')
R('| step 4 is the first real test of the kernel\'s hardest mechanism |','| step 7 is the first real test of the kernel\'s hardest mechanism |')
R('''| **The W6002 count** of the tree is unknown until L0's check exists | N1 needs everything Nebula reaches clean, `std.ui` included; the size of that is not known today |''','''| **The W6002, W7006 and raw-wrapper counts** are unknown until steps 14 and 15 deliver them | the size of two migrations, and of step 24 (everything Nebula reaches, `std.ui` included), is not known today; G1 exists for this |
| **No number of (P) or (S) exists yet.** That user cycles under `-icount` are the same in every run is expected, not measured; the 1% and 0.2% bounds have never been run | step 1 finds out on HEAD, before anything changes; if the counts spread, the bounds widen to the spread and decision 5.1 is put again |
| **The large workloads are not counted on a Linux host** here (no hardware counter) | a slowdown of a Linux-only path of std that `single_speed` does not exercise is seen on brixOS only if brixOS shares the path; a host with a counter closes it |
| **Step 26's threshold** (3 x at 4 workers) is a proposal, on a build machine with 4 processors that other jobs share | a noisy or missed measurement holds the step; decision 5.14 lets the owner reset it |
| **How many threads the desktop and the WebKit port need** is not measured | decision 5.2's bounds may be small or generous; step 11's list shows it, and they are constants |
| **The three designs still use the old names** (`std.mem.shared`, S1, L6, K4, the old step order) | a reader of them must apply 3.6 #16 to #24 until they are revised |''')
R('| 200 Safe Threads in reads are 200 polls for each pipe write or key press, until K5\'s wake lists |','| 200 Safe Threads in reads are 200 polls for each pipe write or key press, until K5b\'s wake lists |')
R('(shared objects after `dlopen`); K5 |','(shared objects after `dlopen`); K5b |')
R('| std.task is correct and serial there until L11 |','| std.task is correct and serial there until L11, which has no date (decision 5.13) |')
# 6.2
R('it; `tools/check_bootstrap.sh` is\n   step 5\'s gate.','it; `tools/check_bootstrap.sh` is\n   the gate of steps 6 and 8.')
R('''7. **Ergonomics**: V12 is the restriction every user meets first; if
   it makes tasks unusable for text and containers, L12 moves forward.''','''7. **Ergonomics**: V12 is the restriction every user meets first;
   step 27 lifts it right after the pool runs.''')
open(p,'w').write(t)
print('bad',bad)
