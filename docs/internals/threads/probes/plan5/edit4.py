p='SMART-THREADS.md'
t=open(p).read()
bad=0
def R(a,b,count=1):
    global t,bad
    n=t.count(a)
    if n!=count:
        print('MISMATCH',n,'x:',a[:70].replace('\n','/')); bad+=1; return
    t=t.replace(a,b)
R('''does not exist where sema reports); the tag check. `Scope.thread` is
refused until step 22 (E9001 "Safe Threads arrive with L6b"). *std*''','''does not exist where sema reports); the tag check. *std*''')
R('(words, locks, the typed layer), **std.mem / std.owned** (the shared','(words, locks, the typed layer), **std.shared / std.owned** (the shared')
R("| 2 | L6's serial std.task |","| 2 | L6a's serial std.task |")
R("| 15 | Nebula | its source lands on L6's serial tasks (step N1)","| 15 | Nebula | its source lands on L6a's serial tasks (step N1)")
R('K3: alert, lent level.   K4: priority, affinity,','K3: alert, lent level.   K4a, K4b: priority, affinity,')
R('| B11 | N1, step 18 and L2 sized against section 6 |','| B11 | N1, the old step 18 (L6 with S2b) and L2 sized against section 6 |')
R('the allocation path use must be off it before L6 |','the allocation path use must be off it before step 21 |')
R('1. **Silent memory corruption from a flush error** (step 4).','1. **Silent memory corruption from a flush error** (step 7).')
R('`ir/thread_check.mlx` before L6; restriction over analysis.','`ir/thread_check.mlx` before step 21 (G2); restriction over analysis.')
R('''8. **The serial std.task of L6 hides concurrency bugs** until S3 runs
   the same fixtures in parallel; Safe Threads are concurrent from L6.''','''8. **The serial std.task of step 21 hides concurrency bugs** until S3
   runs the same fixtures in parallel; Safe Threads are concurrent from
   step 22.''')
open(p,'w').write(t)
print('bad',bad)
