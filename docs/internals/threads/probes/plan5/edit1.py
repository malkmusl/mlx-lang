import sys
p='SMART-THREADS.md'
t=open(p).read()
bad=0
def R(a,b,count=1):
    global t,bad
    n=t.count(a)
    if n!=count:
        print('MISMATCH',n,'x:',a[:70].replace('\n','/')); bad+=1; return
    t=t.replace(a,b)
# headings and kept kernel steps
R('#### Step 3. K2a: the groundwork','#### Step 5. K2a: the groundwork')
R('#### Step 4. K2: one space','#### Step 7. K2: one space')
R('  new tool beside `projects/brix/tools/sysinfo`; (P) within 1%.','  new tool beside `projects/brix/tools/sysinfo`; (P) within step 1\'s\n  bounds, at `-smp 1` and `-smp 4`.')
R('  1. `layout.mlx`: `Vector.FLUSH = 0xF4` (0xF0 to 0xF3 are taken).','  1. `projects/brix/layout.mlx`: `Vector.FLUSH = 0xF4` (0xF0 to 0xF3\n     are taken).')
R('state and leave; the last processor to leave frees the space);','state and leave; the last processor to leave frees the space); the\n     bounds of decision 5.2 (a first thread always finds a slot);')
R('over a `HELD` brief; one line in `wakesAlone` (decision 5.6).','over a `HELD` brief; one line in `wakesAlone` (3.6 #19).')
R('  threads until `too_many`, then 1,000 spawn and join rounds; a','  threads until `too_many` (and a new process still starts), then\n  1,000 spawn and join rounds; a')
# page one: gates
R('''needed to start. The owner is asked again at three gates: **G1** before
the source migrations of steps 14 and 15, with their counts in hand;
**G2** before step 21, after the review of the three analyses, with
decisions 5.4 to 5.7, 5.11 and 5.12; **G3** before step 26, after the
pool's models, with the speedup threshold of decision 5.14.''','''needed to start. The owner is asked again at three gates: **G1** before
the source migrations of steps 14 and 15, with their counts in hand
(decisions 5.9 and 5.12); **G2** before step 21, after the review of
the three analyses (5.4 to 5.7 and 5.11); **G3** before step 26, after
the pool's models (5.8 and the speedup threshold, 5.14).''')
# section 2
R('const box = try std.owned.Box(Node).init(std.mem.shared, node)','const box = try std.owned.Box(Node).init(std.shared.heap, node)')
R('// (for a Safe Thread\'s body from step L6; for tasks W7002 from L6 and E7008 from L7)','// (for a Safe Thread\'s body from step 22; for tasks W7002 from step 21 and E7008 from step 23)')
i=t.index('- **Restrictions of the first version** (LANG "V1-V14"'); j=t.index('---\n\n## 3. The interfaces between the layers')
t=t[:i]+'''- **Restrictions of the first version**: the table in section 1 has
  those a user meets, with what is written instead and when each comes
  back; LANG "V1-V14" has all of them with their reasons. Changed here:
  **V5** no longer takes "handling a task's error without propagating
  it" (step 20 lets a parent `match` on it); it keeps the payload
  captures and the moves out of optionals and fields. **V15** (new,
  K12): no std container crosses a thread, even by move (`ArrayList`
  is LOCAL by its allocator). **V16** (new, K11): no user-written
  shared allocator (`SharedAllocator` is sealed).

'''+t[j:]
# section 3.1 step column
R('| a thread handle, or with flag 1 the id | K2 (flags suspended 2, counted 4: K4) |','| a thread handle, or with flag 1 the id | K2 (flags suspended 2: K4a; counted 4: K4b) |')
R('K2 (owner 2, wide 4, alertable 16: K3; idle 8: K4; shared 1: X1)','K2 (owner 2, wide 4, alertable 16: K3; idle 8: K4b; shared 1: X1)')
R('| 94 | `thread_set` | handle or 0, `what`, `value` | 0 | K4 |','| 94 | `thread_set` | handle or 0, `what`, `value` | 0 | K4a: affinity, name, event thread, suspend, resume; K4b: priority, energy, domain, counted |')
R('| 95 | `thread_get` | handle or 0, `what`, `into*`, `capacity` | bytes | K4 |','| 95 | `thread_get` | handle or 0, `what`, `into*`, `capacity` | bytes | K4a (as 94; the record and the times) |')
R('| 96 | `system_topology` | `into*`, `capacity` | bytes | K4 |','| 96 | `system_topology` | `into*`, `capacity` | bytes | K4b |')
R('| count (128-byte records) | K4 |','| count (128-byte records) | K4a (the accounting beyond the times: K4b) |')
R('| 101 | `pool_watch` | `block*` (32 bytes) | 0 | K4 |','| 101 | `pool_watch` | `block*` (32 bytes) | 0 | K4b |')
R('new statuses `too_many` for a full table, `owner_gone` (28).','new status `owner_gone` (28); `too_many` (it exists) for a full\ntable.')
# 3.3
R('''declared in their homes (`std/src/thread.mlx` + `thread/`, `sync.mlx` +
`sync/`, `task.mlx` + `task/`); a run-time check behind each of E7016,
E7017, E7018.''','''declared in their **five homes** (`std/src/thread.mlx` + `thread/`,
`sync.mlx` + `sync/`, `task.mlx` + `task/`, `owned.mlx`, `shared.mlx`);
a run-time check behind each of E7016, E7017, E7018.''')
R('own blocked count (call 101, K4).','own blocked count (call 101, K4b).')
# 3.4
R('''task.parallel_for(T, items, |x| { }), parallel_for_at, parallel_try, parallel_range, parallel_reduce
task.checkpoint() -> Error!void            task.pipeline (step S4)''','''task.parallel_for(T, items, |x| { }), parallel_for_at, parallel_try, parallel_range, parallel_reduce
task.parallel_chunks(T, items: []T, size, |at, chunk| { })            // chunk: a distinct []T a run
task.parallel_map(S, T, source: []const S, target: []T, size, |at, source, chunk| { })
                                           // every run reads the whole source; chunk: a distinct part of target
task.checkpoint() -> Error!void            task.pipeline (step 31)''')
R('std.owned: Box(T), List(T);  std.Region;  std.mem.shared : SharedAllocator','std.owned: Box(T), List(T);  std.Region;  std.shared.heap : std.shared.SharedAllocator')
R('''Type parameters may be left out where a later argument fixes them
(`task.parallel_for(tiles, |tile| ...)`).''','''Type parameters may be left out where a later argument fixes them
(`task.parallel_for(tiles, |tile| ...)`). The two primitives added
here (3.6 #17): `parallel_chunks` cuts `items` into pieces of `size`
elements, each run getting its first index and its own piece;
`parallel_map` gives every run the whole `source`, read-only, and its
own piece of `target`. `S` and `T` are plain (no address inside); std
traps at entry when `source` and `target` overlap. Both are T1 rows
with the call as their extent and need no rule that `parallel_for`
does not need: a run's piece is a block parameter, which cannot be
kept, stored or sent.''')
# 3.5
R('''class-qualified type or a block literal, its thread parts only in the
safe-thread regime; W6002 and W7005 are errors in that regime; the tag''','''class-qualified type or a block literal, its thread parts only in the
safe-thread regime; W6002, W7005 and W7006 are errors in that regime,
decided there for the sites in functions that survive
unreachable-function removal (sema cannot know reachability); the tag''')
open(p,'w').write(t)
print('bad',bad)
