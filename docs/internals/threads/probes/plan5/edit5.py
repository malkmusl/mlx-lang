p='SMART-THREADS.md'
t=open(p).read()
# 4.7 compact
i=t.index('### 4.7 Where this round\'s findings on the plan went'); j=t.index('---\n\n## 5. The decisions that are the owner\'s')
new47='''### 4.7 Where this round's findings on the plan went

B: the builder's critic; O: the owner's (B12 and O12 asked for no
change).

| | Finding | Where it is taken |
|---|---|---|
| B1 | (S) could not see a slower brixOS program, and half of it could not run here | 4.0 (S), steps 1, 2, 6; 3.6 #18 |
| B2 | (P) had no build before, was blind at one processor, mixed faults, ticks and calls | 4.0 (P), step 1 |
| B3 | (I) defined one way and used another | 4.0 (Ic), (Is); step 2 |
| B4 | C0 without aarch64; files missing | step 3; 4.0's base set |
| B5 | S1 too large, a third of it untested; the wrapping served a rule that checks nothing yet | steps 6 and 8; the wrapping in steps 22, 23 |
| B6 | no warning channel; reachability unknown where sema reports | step 14 part 1; step 21 |
| B7 | K1 is large; files missing; `current` between edits 2 and 4 | step 4 |
| B8 | X0 needs std's closure made safe; C stacks without a guard on brixOS | step 10 |
| B9 | K2c and K4 both rewrite how the next thread is found | steps 12, 30; 3.6 #24 |
| B10 | `std.mem` is taken; "three homes"; the user clock in no step; L2's std file; `layout.mlx`'s path | 3.3, 3.6 #16, #21; steps 9, 31 |
| B11 | N1, the old step 18 and L2 sized against section 6 | 4.1: N1, L6a and L6b, L2 |
| O1 | "programs do not change" overstated | section 1; decision 5.1 |
| O2 | what the owner's `parallel_for` line takes; Nebula's `unsafe` | section 1; 3.4; step 21; 3.6 #17 |
| O3 | restrictions missing from page one | section 1's table |
| O4 | raw threads' control only in phase D | steps 10, 11 |
| O5 | Observatory absent from page one, late, in pieces | section 1; steps 8, 11, 28 |
| O6 | "first version" tied to no step; "later" without rows; NUMA overstated | section 1; 4.1; steps 27, 32 |
| O7 | no approval in stages; choices without options | section 5: the gates, 5.11 to 5.13, 5.5; 3.6 #19 |
| O8 | the sentence on soundness | the status (header, section 1) |
| O9 | no pass criterion for speed | step 26; decision 5.14 |
| O10 | `return Failure.X` in `!T` and `match` on an open union do not compile | step 20; 3.6 #20 |
| O11 | the bounds not judgeable; the reserve dropped | decision 5.2; step 4; 3.6 #22 |

'''
t=t[:i]+new47+t[j:]
# later paragraph
a='''**Later** (the table in 4.1): L11 (aarch64: x28 and x27 as the arena
registers; tests: the L2, L6 and L8 runtime fixtures under
`tools/aarch64_linux_emulator.py`), L12b, O2, K5b, K6, S5.

'''
assert t.count(a)==1; t=t.replace(a,'')
a='| L11 | aarch64: an arena per thread (x28, x27), std threads there | C0, L2, S1b | large | step 9; decision 5.13 |'
assert t.count(a)==1; t=t.replace(a,'| L11 | aarch64: an arena per thread (x28, x27), std threads there; tested by the L2, L6 and L8 runtime fixtures under `tools/aarch64_linux_emulator.py` | C0, L2, S1b | large | step 9; decision 5.13 |')
# checked: compact
i=t.index('## Checked for this document')
t=t[:i]+'''## Checked for this document

- **Read**: this plan's earlier version and both critics' findings
  whole; SMART-INTERFACE.md sections 0 to 12; of SMART-RUNTIME.md 1.1,
  1.6, 4.4, 5, 6, 7 and 8; of SMART-LANG.md its open list (O1 to O7,
  V1 to V14), 0, 2.6 and 8. **Not read again for this round**: the
  rest of those two, and THREADS.md beyond its headings; their facts
  are used as the earlier version, whose author read all four whole,
  cites them.
- **Checked in the tree** (`mlx-codemap find`, `callers`, `outline`,
  and reading): `handleFor` in `std/bootstrap/os/host.brixos.mlx`, its
  26 call sites, its `u32` words and `transfer`'s retry;
  `counters.mlx`'s four words; `WORDS = 17` in the kernel and in the
  binding; `brix_trap`'s `running > 1` before `noteQuiet`; `kickIdle`
  and `smp.idleProcessor`; `Scheduler.LEAST`, `PER_PROCESSOR`,
  `eachProcessor()` in `main.mlx` and `layout.Memory.othersFor`;
  `shell.start`; `process_list`'s 64-byte record (no free word);
  `pages.brixos.mlx`'s empty `sleepOn`; mlxlibc's imports of the
  closure's os modules, its `mprotect` guard and its answers for calls
  10, 157 and 204 on brixOS; `mlx-profile` (ptrace, one thread);
  `Severity.warning` only in `diagnostic.mlx`; the compiler files that
  carry a thread builtin today; `std.mem` as `std/bootstrap/mem.mlx`
  (4,424 uses) and `std.time` as `std/bootstrap/time.mlx`; the two
  aarch64-android packages of `build.mlx`; the 34 `tools/check_brix*.sh`;
  no hardware counter and 4 processors on this machine; every path
  named in a step's Files, where it exists today.
- **Probes** (`probes/plan5/`, with `mlx-out/bin/compiler/mlx4`):
  `alias/` (a module that re-exports another's functions runs, and its
  callers' text is 467 bytes against 435: 3.6 #16). Run again:
  `owner4/open3`, `open6` (E4001), `open4` (no `match` on an open
  union), `catch4`, `catch6` (exit 13), `let1`. Read: `builder/wa`,
  `wc` (one blank line: 11 bytes differ, all outside the two loaded
  segments).
- **Not done**: QEMU and `tools/check_brix*.sh` were not run (another
  job had the machine), so no number of (P) or (S) exists and step 1
  is their first run. The three designs were not edited (3.6 lists
  what changes in them). No file of the repository was changed.
'''
open(p,'w').write(t)
