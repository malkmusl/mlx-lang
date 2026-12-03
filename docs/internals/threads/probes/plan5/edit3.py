p='SMART-THREADS.md'
t=open(p).read()
bad=0
def R(a,b,count=1):
    global t,bad
    n=t.count(a)
    if n!=count:
        print('MISMATCH',n,'x:',a[:70].replace('\n','/')); bad+=1; return
    t=t.replace(a,b)
R('| 21 | L6a | task, each and scope blocks; the capture table; the regime gate; `std.task` serial | L5, S2 | large |','| 21 | L6a | task, each and scope blocks; the capture table; the regime gate; `std.task` serial | L5 | large |')
R('| yes, with K7\'s five sentences |','| yes, with K7\'s sentences (in step 14) |')
R('| the four sentences of step 14 | L0 |','| the four sentences of step 14; the gate in step 21 | L0, L6a |')
R('''    those 75 bytes). For steps that change the compiler: C0, L2, L3,
    L4, L5, L6a.''','''    those 75 bytes). For steps that change the compiler: C0, L0, L1,
    L2, L3, L4, L5, L6a, L6b, L12a.''')
R('''    probe) and nothing that is loaded. For steps that edit sources and
    say which programs stay the same: L0, L1, S1a, S1b, S2, L7.''','''    probe) and nothing that is loaded. For steps that edit sources and
    say which programs stay the same: S1a, S1b, S2, and the migrations
    of L0, L1, L6b and L7.''')
R('''the regime is an error there (sema cannot decide it: reachability
does not exist where sema reports); the tag check. `Scope.thread` is
refused until step 22 (E9001 "Safe Threads arrive with L6b"). *std*''','''the regime is an error there (sema cannot decide it: reachability
does not exist where sema reports); the tag check. *std*''')
R('''implementation (every task at its spawn, `parallel_*` inline, with the
arena reset a run), and `parallel_chunks` and `parallel_map` (3.4,
3.6 #17).''','''implementation (every task at its spawn, `parallel_*` inline, with the
arena reset a run), `parallel_chunks` and `parallel_map` (3.4,
3.6 #17), and no `Scope.thread` yet.''')
R('(a) Later, unscheduled: no aarch64 program here uses threads (the two Android packages link none); tasks are correct and serial there, a Safe Thread does not compile.','(a) Later, unscheduled: no aarch64 program in the tree is known to need a thread (the Android packages are the aarch64 programs); tasks are correct and serial there, a Safe Thread does not compile.')
R('''- **Files** (`compiler/selfhost/`): `sema/builtins/kind.mlx`,
  `registry.mlx`, `analyze.mlx`; `ir/lir.mlx` (opcodes), `ir/lower.mlx`
  (beside `lowerSpawnThread`), `ir/optimize.mlx` and `ir/inline.mlx`
  (the barrier), `ir/function_dce.mlx` (the probe's gate is read after
  it);''','''- **Files** (`compiler/selfhost/`; the first seven are where
  `@spawnThread` and `@threadPointer` are handled today):
  `sema/builtins/kind.mlx`, `registry.mlx`, `analyze.mlx`,
  `atomic_arguments.mlx`, `sema/declarations.mlx`, `ir/lir.mlx`
  (opcodes), `ir/lower.mlx` (beside `lowerSpawnThread`); `ir/escape.mlx`,
  `ir/optimize.mlx` and `ir/inline.mlx` (the barrier),
  `ir/function_dce.mlx` (the probe's gate is read after it);''')
open(p,'w').write(t)
print('bad',bad)
